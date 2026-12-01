//// Live Windows lifecycle, end to end and in Gleam only:
////
////   1. Install the real VideoPuller-Setup.exe silently into a private folder.
////   2. Start a private Jellyfin Server (own data dir and port), run its setup
////      wizard over HTTP, create an API key and a TV Shows library pointing at
////      Video Puller's library folder, and link Video Puller to it.
////   3. Add a real YouTube playlist from the dashboard and start downloads.
////   4. Verify the files, sidecars, archive, dashboard records and that every
////      file decodes.
////   5. Verify Jellyfin indexes every episode and plays it: direct stream
////      decode, transcoded HLS decode, and a reported playback session.
////   6. Watched rotation: an episode marked watched is removed, while a
////      watched episode that is currently playing is protected until it stops.
////   7. Age rotation: shrinking the download window removes exactly the
////      episodes older than the window, and removed videos never come back.
////   8. Uninstall, keeping the media library.
////
//// Requires network access to YouTube and a local Jellyfin Server install.
////
////   VIDEO_PULLER_WINDOWS_SETUP          VideoPuller-Setup.exe (required)
////   VIDEO_PULLER_LIFECYCLE_URL          YouTube playlist or channel URL
////   VIDEO_PULLER_LIFECYCLE_LABEL        show name for that URL
////   JELLYFIN_SERVER_EXE                 jellyfin.exe to run privately
////   VIDEO_PULLER_LIFECYCLE_CAPTURE_DIR  logs (default: next to the workspace)
////   VIDEO_PULLER_LIFECYCLE_KEEP=1       keep the workspace afterwards
////
//// Run from the repository root: gleam run -m acceptance/windows/lifecycle

import acceptance/windows/common as c
import engine/channel_import
import engine/download_history
import engine/subscription_progress
import engine/ytdl_sub
import envoy
import gleam/bit_array
import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp
import infra/platform
import simplifile
import tooling/system

const default_url =
  "https://www.youtube.com/playlist?list=PLZHQObOWTQDPD3MizzM2xVFitgF8hE_ab"

const default_label = "Essence of Linear Algebra"

const default_jellyfin = "C:/Program Files/Jellyfin/Server/jellyfin.exe"

const check_timeout = 2_700_000

type Ctx {
  Ctx(
    root: String,
    installer: String,
    install: String,
    state: String,
    media: String,
    port: Int,
    url: String,
    captures: String,
    source_url: String,
    label: String,
  )
}

type Jellyfin {
  Jellyfin(
    url: String,
    pid: Int,
    user: String,
    password: String,
    token: String,
    api_key: String,
    user_id: String,
    library_id: String,
  )
}

type Episode {
  Episode(id: String, name: String, path: String, played: Bool, position: Int)
}

pub fn main() -> Nil {
  let assert Ok(root) = system.temp_directory("VP lifecycle ")
  let root = platform.normalize_path(root)
  let captures =
    envoy.get("VIDEO_PULLER_LIFECYCLE_CAPTURE_DIR")
    |> result.unwrap(root <> "-captures")
  c.directory(captures)
  let port = system.free_port()
  let install = platform.join(root, "Video Puller")
  let ctx =
    Ctx(
      root: root,
      installer: c.env("VIDEO_PULLER_WINDOWS_SETUP"),
      install: install,
      state: platform.join(install, "state"),
      media: platform.join(root, "My Videos"),
      port: port,
      url: "http://127.0.0.1:" <> int.to_string(port),
      captures: captures,
      source_url: envoy.get("VIDEO_PULLER_LIFECYCLE_URL")
        |> result.unwrap(default_url),
      label: envoy.get("VIDEO_PULLER_LIFECYCLE_LABEL")
        |> result.unwrap(default_label),
    )
  step("workspace " <> root <> ", logs " <> captures)
  system.protect(
    fn() {
      install_setup(ctx)
      let jellyfin = start_jellyfin(ctx)
      system.protect(fn() { lifecycle(ctx, jellyfin) }, fn() {
        stop_jellyfin(jellyfin)
      })
    },
    fn() {
      let _ = system.attempt(fn() { quit_app(ctx) })
      let _ = system.attempt(fn() { uninstall(ctx) })
      case envoy.get("VIDEO_PULLER_LIFECYCLE_KEEP") {
        Ok("1") -> step("kept workspace " <> root)
        _ -> {
          let _ = system.remove_tree(root)
          Nil
        }
      }
    },
  )
  step("LIFECYCLE PASSED")
}

fn lifecycle(ctx: Ctx, jellyfin: Jellyfin) -> Nil {
  let jellyfin = configure_jellyfin(ctx, jellyfin)
  link_video_puller(ctx, jellyfin)
  start_app(ctx)
  let files = download(ctx)
  verify_library(ctx, files)
  let episodes = verify_jellyfin(ctx, jellyfin, files)
  watched_rotation(ctx, jellyfin, episodes)
  age_rotation(ctx, jellyfin)
  upgrade_running_install(ctx)
  quit_app(ctx)
  uninstall(ctx)
  require(
    simplifile.is_directory(show_dir(ctx)) == Ok(True),
    "uninstall must keep the downloaded library",
  )
}

// ---------------------------------------------------------------- install --

fn install_setup(ctx: Ctx) -> Nil {
  step("installing " <> ctx.installer)
  let log = platform.join(ctx.captures, "setup.log")
  let output =
    run(
      ctx.installer,
      [
        "/VERYSILENT",
        "/SUPPRESSMSGBOXES",
        "/NORESTART",
        "/SP-",
        "/DIR=" <> windows_path(ctx.install),
        "/MEDIADIR=" <> windows_path(ctx.media),
        "/PORT=" <> int.to_string(ctx.port),
        "/MINFREEGB=1",
        "/TASKS=",
        "/LOG=" <> windows_path(log),
      ],
      900_000,
    )
  require(
    output.exit_code == 0,
    "Setup failed: " <> read_or(log, output.output),
  )
  list.each(["VideoPuller.exe", "installation.json"], fn(name) {
    require(
      c.exists(platform.join(ctx.install, name)),
      "Setup did not install " <> name,
    )
  })
  require(c.exists(config_path(ctx)), "Setup did not write windows-config.json")
}

/// Run Setup again over the running installation, as an update does: it must
/// stop the app, keep settings, channels, history and media, and start again.
fn upgrade_running_install(ctx: Ctx) -> Nil {
  step("upgrading the running installation with Setup")
  let channels_file = platform.join(ctx.state, "ytdl-sub/channels.txt")
  let channels = c.read(channels_file)
  let config = c.read(config_path(ctx))
  let downloads = c.query_int(database(ctx), "SELECT count(*) FROM seen_videos")
  let log = platform.join(ctx.captures, "upgrade.log")
  let output =
    run(
      ctx.installer,
      [
        "/VERYSILENT",
        "/SUPPRESSMSGBOXES",
        "/NORESTART",
        "/SP-",
        "/DIR=" <> windows_path(ctx.install),
        "/TASKS=",
        "/LOG=" <> windows_path(log),
      ],
      900_000,
    )
  require(
    output.exit_code == 0,
    "upgrading over the running app failed: " <> read_or(log, output.output),
  )
  require(!c.health(ctx.url), "Setup left the old app running during upgrade")
  require(c.read(channels_file) == channels, "upgrade changed the channels")
  require(c.read(config_path(ctx)) == config, "upgrade changed the settings")
  start_app(ctx)
  require(
    c.query_int(database(ctx), "SELECT count(*) FROM seen_videos") == downloads,
    "upgrade lost download history",
  )
  require(has_archive(show_dir(ctx)), "upgrade removed the download archive")
}

fn uninstall(ctx: Ctx) -> Nil {
  case
    c.names(ctx.install)
    |> list.filter(fn(name) {
      string.starts_with(name, "unins")
      && string.ends_with(string.lowercase(name), ".exe")
    })
  {
    [] -> Nil
    [name, ..] -> {
      step("uninstalling")
      let _ =
        run(
          platform.join(ctx.install, name),
          ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"],
          180_000,
        )
      c.eventually("Uninstall did not remove the application", 120_000, fn() {
        system.sleep(1000)
        !c.exists(platform.join(ctx.install, "VideoPuller.exe"))
      })
    }
  }
}

// --------------------------------------------------------------- jellyfin --

fn start_jellyfin(ctx: Ctx) -> Jellyfin {
  let executable =
    envoy.get("JELLYFIN_SERVER_EXE") |> result.unwrap(default_jellyfin)
  require(
    c.exists(executable),
    "Jellyfin Server is not installed: " <> executable,
  )
  let port = other_free_port(ctx.port)
  let data = platform.join(ctx.root, "jellyfin")
  c.directory(platform.join(data, "config"))
  c.write(platform.join(data, "config/network.xml"), network_xml(port))
  let pid =
    launch(executable, [
      "--datadir",
      windows_path(data),
      "--cachedir",
      windows_path(platform.join(data, "cache")),
      "--logdir",
      windows_path(platform.join(ctx.captures, "jellyfin-logs")),
    ])
  let url = "http://127.0.0.1:" <> int.to_string(port)
  step("private Jellyfin pid " <> int.to_string(pid) <> " at " <> url)
  let jellyfin = Jellyfin(url, pid, "vp-lifecycle", "", "", "", "", "")
  c.eventually("Jellyfin did not start", 240_000, fn() {
    system.sleep(1000)
    case system.request(url <> "/System/Info/Public", [], 5000) {
      Ok(response) -> response.status == 200
      Error(_) -> False
    }
  })
  jellyfin
}

fn stop_jellyfin(jellyfin: Jellyfin) -> Nil {
  let _ =
    powershell(
      "Stop-Process -Id " <> int.to_string(jellyfin.pid) <> " -Force",
      60_000,
    )
  Nil
}

fn network_xml(port: Int) -> String {
  let port = int.to_string(port)
  "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<NetworkConfiguration xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">
  <InternalHttpPort>" <> port <> "</InternalHttpPort>
  <PublicHttpPort>" <> port <> "</PublicHttpPort>
  <EnableHttps>false</EnableHttps>
  <EnableUPnP>false</EnableUPnP>
  <AutoDiscovery>false</AutoDiscovery>
  <EnableRemoteAccess>false</EnableRemoteAccess>
  <LocalNetworkAddresses><string>127.0.0.1</string></LocalNetworkAddresses>
</NetworkConfiguration>
"
}

/// Run the first-start wizard, sign in, mint an API key and add the library.
fn configure_jellyfin(ctx: Ctx, jellyfin: Jellyfin) -> Jellyfin {
  step("running the Jellyfin setup wizard")
  let password = "Vp-" <> system.unique() <> "-pass"
  until_ok("Jellyfin startup configuration", fn() {
    jf(jellyfin, "GET", "/Startup/Configuration", None, None)
  })
  until_ok("Jellyfin startup culture", fn() {
    jf(
      jellyfin,
      "POST",
      "/Startup/Configuration",
      None,
      Some(
        json.object([
          #("UICulture", json.string("en-US")),
          #("MetadataCountryCode", json.string("US")),
          #("PreferredMetadataLanguage", json.string("en")),
        ]),
      ),
    )
  })
  until_ok("Jellyfin first user", fn() {
    jf(jellyfin, "GET", "/Startup/User", None, None)
  })
  until_ok("Jellyfin administrator", fn() {
    jf(
      jellyfin,
      "POST",
      "/Startup/User",
      None,
      Some(
        json.object([
          #("Name", json.string(jellyfin.user)),
          #("Password", json.string(password)),
        ]),
      ),
    )
  })
  until_ok("Jellyfin remote access", fn() {
    jf(
      jellyfin,
      "POST",
      "/Startup/RemoteAccess",
      None,
      Some(
        json.object([
          #("EnableRemoteAccess", json.bool(False)),
          #("EnableAutomaticPortMapping", json.bool(False)),
        ]),
      ),
    )
  })
  until_ok("Jellyfin wizard completion", fn() {
    jf(jellyfin, "POST", "/Startup/Complete", None, None)
  })
  let session =
    until_ok("Jellyfin sign in", fn() {
      jf(
        jellyfin,
        "POST",
        "/Users/AuthenticateByName",
        None,
        Some(
          json.object([
            #("Username", json.string(jellyfin.user)),
            #("Pw", json.string(password)),
          ]),
        ),
      )
    })
  let token = body_field(session, ["AccessToken"], decode.string)
  let user_id = body_field(session, ["User", "Id"], decode.string)
  let app = "VideoPullerLifecycle"
  let _ =
    until_ok("Jellyfin API key", fn() {
      jf(jellyfin, "POST", "/Auth/Keys?app=" <> app, Some(token), None)
    })
  let keys =
    until_ok("Jellyfin API keys", fn() {
      jf(jellyfin, "GET", "/Auth/Keys", Some(token), None)
    })
  let key_decoder = {
    use name <- decode.field("AppName", decode.string)
    use key <- decode.field("AccessToken", decode.string)
    decode.success(#(name, key))
  }
  let assert Ok(#(_, api_key)) =
    body_field(keys, ["Items"], decode.list(key_decoder))
    |> list.find(fn(pair) { pair.0 == app })
    as "the new Jellyfin API key is not listed"
  let library = library_dir(ctx)
  c.directory(library)
  let _ =
    until_ok("Jellyfin TV Shows library", fn() {
      jf(
        jellyfin,
        "POST",
        "/Library/VirtualFolders?name=YouTube&collectionType=tvshows&refreshLibrary=false&paths="
          <> encode(windows_path(library)),
        Some(token),
        Some(
          json.object([
            #(
              "LibraryOptions",
              json.object([#("EnableRealtimeMonitor", json.bool(False))]),
            ),
          ]),
        ),
      )
    })
  let folder_decoder = {
    use name <- decode.field("Name", decode.string)
    use id <- decode.field("ItemId", decode.string)
    use locations <- decode.field("Locations", decode.list(decode.string))
    decode.success(#(name, id, locations))
  }
  let folders =
    until_ok("Jellyfin libraries", fn() {
      jf(jellyfin, "GET", "/Library/VirtualFolders", Some(token), None)
    })
    |> body_field([], decode.list(folder_decoder))
  let assert Ok(#(_, library_id, locations)) =
    list.find(folders, fn(folder) { folder.0 == "YouTube" })
    as "the YouTube library was not created"
  require(
    list.map(locations, key) == [key(library)],
    "Jellyfin library points somewhere else: " <> string.inspect(locations),
  )
  step("Jellyfin ready: user " <> user_id <> ", library " <> library_id)
  Jellyfin(
    ..jellyfin,
    password: password,
    token: token,
    api_key: api_key,
    user_id: user_id,
    library_id: library_id,
  )
}

/// Link Video Puller exactly as a user would after Jellyfin setup, with
/// watched-video deletion enabled.
fn link_video_puller(ctx: Ctx, jellyfin: Jellyfin) -> Nil {
  let key_file = platform.join(ctx.state, "jellyfin-api-key.txt")
  c.write(key_file, jellyfin.api_key)
  let assert Ok(fields) =
    decode.run(
      c.json_file(config_path(ctx)),
      decode.dict(decode.string, decode.dynamic),
    )
  let link =
    json.object([
      #("url", json.string(jellyfin.url)),
      #("api_key_file", json.string(windows_path(key_file))),
      #("library_id", json.string(jellyfin.library_id)),
      #("user_id", json.string(jellyfin.user_id)),
      #("delete_watched", json.bool(True)),
    ])
  let updated =
    fields
    |> dict.to_list
    |> list.filter(fn(pair) { pair.0 != "jellyfin" })
    |> list.map(fn(pair) { #(pair.0, dynamic_json(pair.1)) })
    |> list.append([#("jellyfin", link)])
  c.write(config_path(ctx), json.to_string(json.object(updated)))
}

fn jellyfin_episodes(jellyfin: Jellyfin) -> List(Episode) {
  let episode_decoder = {
    use id <- decode.field("Id", decode.string)
    use name <- decode.field("Name", decode.string)
    use path <- decode.optional_field("Path", "", decode.string)
    use played <- decode.optional_field(
      "UserData",
      False,
      decode.at(["Played"], decode.bool),
    )
    use position <- decode.optional_field(
      "UserData",
      0,
      decode.at(["PlaybackPositionTicks"], decode.int),
    )
    decode.success(Episode(id, name, path, played, position))
  }
  until_ok("Jellyfin episodes", fn() {
    jf(
      jellyfin,
      "GET",
      "/Items?ParentId="
        <> jellyfin.library_id
        <> "&UserId="
        <> jellyfin.user_id
        <> "&Recursive=true&IncludeItemTypes=Episode&Fields=Path,MediaSources&EnableUserData=true",
      Some(jellyfin.api_key),
      None,
    )
  })
  |> body_field(["Items"], decode.list(episode_decoder))
}

fn refresh_jellyfin(jellyfin: Jellyfin) -> Nil {
  let _ =
    until_ok("Jellyfin library refresh", fn() {
      jf(jellyfin, "POST", "/Library/Refresh", Some(jellyfin.api_key), None)
    })
  Nil
}

/// Jellyfin indexes exactly the files on disk (by path).
fn wait_for_index(jellyfin: Jellyfin, files: List(String)) -> List(Episode) {
  refresh_jellyfin(jellyfin)
  let expected = files |> list.map(key) |> list.sort(string.compare)
  c.eventually(
    "Jellyfin did not index exactly " <> string.inspect(expected),
    600_000,
    fn() {
      system.sleep(3000)
      let indexed =
        jellyfin_episodes(jellyfin)
        |> list.map(fn(episode) { key(episode.path) })
        |> list.sort(string.compare)
      indexed == expected
    },
  )
  jellyfin_episodes(jellyfin)
}

fn mark_played(jellyfin: Jellyfin, episode: Episode) -> Nil {
  let modern =
    jf(
      jellyfin,
      "POST",
      "/UserPlayedItems/" <> episode.id <> "?userId=" <> jellyfin.user_id,
      Some(jellyfin.token),
      None,
    )
  case success(modern) {
    True -> Nil
    False -> {
      let legacy =
        jf(
          jellyfin,
          "POST",
          "/Users/" <> jellyfin.user_id <> "/PlayedItems/" <> episode.id,
          Some(jellyfin.token),
          None,
        )
      require(success(legacy), "cannot mark " <> episode.name <> " played")
    }
  }
  c.eventually("Jellyfin did not record the watched state", 30_000, fn() {
    jellyfin_episodes(jellyfin)
    |> list.any(fn(item) { item.id == episode.id && item.played })
  })
}

fn report_playback(jellyfin: Jellyfin, episode: Episode, path: String) -> Nil {
  let response =
    jf(
      jellyfin,
      "POST",
      path,
      Some(jellyfin.token),
      Some(
        json.object([
          #("ItemId", json.string(episode.id)),
          #("MediaSourceId", json.string(episode.id)),
          #("PlaySessionId", json.string("vp-lifecycle")),
          #("PositionTicks", json.int(0)),
          #("CanSeek", json.bool(True)),
          #("IsPaused", json.bool(False)),
          #("PlayMethod", json.string("DirectPlay")),
        ]),
      ),
    )
  require(success(response), "Jellyfin rejected playback report " <> path)
}

fn jf(
  jellyfin: Jellyfin,
  method: String,
  path: String,
  token: Option(String),
  payload: Option(json.Json),
) -> system.HttpResponse {
  let authorization =
    "MediaBrowser Client=\"VideoPullerLifecycle\", Device=\"Gleam\", DeviceId=\"vp-lifecycle\", Version=\"1.0.0\""
    <> case token {
      Some(value) -> ", Token=\"" <> value <> "\""
      None -> ""
    }
  let headers = [
    #("Authorization", authorization),
    #("Accept", "application/json"),
  ]
  case payload {
    Some(body) ->
      http(
        method,
        jellyfin.url <> path,
        [#("Content-Type", "application/json"), ..headers],
        bit_array.from_string(json.to_string(body)),
      )
    None -> http(method, jellyfin.url <> path, headers, <<>>)
  }
}

// ------------------------------------------------------------ video puller --

fn start_app(ctx: Ctx) -> Nil {
  step("starting Video Puller at " <> ctx.url)
  let _ =
    launch(platform.join(ctx.install, "VideoPuller.exe"), ["--background"])
  c.eventually("Video Puller did not become healthy", 180_000, fn() {
    system.sleep(1000)
    c.health(ctx.url)
  })
}

fn quit_app(ctx: Ctx) -> Nil {
  let executable = platform.join(ctx.install, "VideoPuller.exe")
  case c.exists(executable) {
    False -> Nil
    True -> {
      let _ = run(executable, ["--quit"], 120_000)
      c.eventually("Video Puller did not stop", 60_000, fn() {
        system.sleep(500)
        !c.health(ctx.url)
      })
    }
  }
}

/// Add the source from the dashboard, start downloads and wait until at least
/// two episodes exist (retrying checks when YouTube throttles a download).
fn download(ctx: Ctx) -> List(String) {
  save_settings(ctx, 0, False)
  step("adding " <> ctx.source_url <> " as " <> ctx.label)
  let added =
    post_form(ctx, "/subscriptions/channels/add", [
      #("channel_url", ctx.source_url),
      #("channel_label", ctx.label),
    ])
  require(
    redirect_or_ok(added),
    "adding the channel failed: " <> body_text(added),
  )
  // The dashboard stages the desired list; the next check applies it to the
  // active channels.txt.
  let channels_file = platform.join(ctx.state, "ytdl-sub/channels.txt")
  let desired =
    channel_import.read_desired_channels(channels_file) |> result.unwrap([])
  require(
    list.any(desired, fn(channel) { channel.label == Some(ctx.label) }),
    "the dashboard did not save the new channel: " <> string.inspect(desired),
  )
  run_check(ctx, "/subscriptions/start")
  require(
    string.contains(c.read(channels_file), ctx.label),
    "the first check did not apply the new channel to channels.txt",
  )
  download_more(ctx, 1)
}

fn download_more(ctx: Ctx, attempt: Int) -> List(String) {
  let files = media_files(ctx)
  step(
    "check "
    <> int.to_string(attempt)
    <> " finished with "
    <> int.to_string(list.length(files))
    <> " episode(s)",
  )
  case list.length(files) >= 2, attempt >= 4 {
    True, _ -> files
    False, True ->
      panic as {
        "YouTube downloads did not produce two episodes; see "
        <> platform.join(ctx.state, "logs")
      }
    False, False -> {
      run_check(ctx, "/subscriptions/poll")
      download_more(ctx, attempt + 1)
    }
  }
}

fn save_settings(ctx: Ctx, days: Int, enabled: Bool) -> Nil {
  let values = [
    #("poll_interval_minutes", "10080"),
    #("workers", "1"),
    #("days", int.to_string(days)),
    #("skip_restricted", "on"),
  ]
  let values = case enabled {
    True -> [#("enabled", "on"), ..values]
    False -> values
  }
  let response = post_form(ctx, "/subscriptions/settings", values)
  require(
    redirect_or_ok(response),
    "saving settings failed: " <> body_text(response),
  )
}

/// Trigger a check and wait until it has finished and every worker is idle.
fn run_check(ctx: Ctx, path: String) -> Nil {
  wait_idle(ctx)
  let before = last_poll(ctx)
  step("requesting a check via " <> path)
  let response = post_form(ctx, path, [])
  require(
    redirect_or_ok(response),
    path <> " was rejected: " <> body_text(response),
  )
  c.eventually("the check did not finish", check_timeout, fn() {
    system.sleep(5000)
    last_poll(ctx) > before
  })
  wait_idle(ctx)
}

fn wait_idle(ctx: Ctx) -> Nil {
  c.eventually("downloads stayed busy", check_timeout, fn() {
    system.sleep(3000)
    subscription_progress.read_snapshots(ctx.state)
    |> list.all(fn(row) { row.status != "running" && row.status != "queued" })
  })
}

fn last_poll(ctx: Ctx) -> Int {
  c.query_int(
    database(ctx),
    "SELECT coalesce(max(last_poll_at), 0) FROM subscription_config",
  )
}

fn post_form(
  ctx: Ctx,
  path: String,
  values: List(#(String, String)),
) -> system.HttpResponse {
  let body =
    values
    |> list.map(fn(pair) { encode(pair.0) <> "=" <> encode(pair.1) })
    |> string.join("&")
    |> bit_array.from_string
  http(
    "POST",
    ctx.url <> path,
    [
      #("Origin", ctx.url),
      #("Content-Type", "application/x-www-form-urlencoded"),
    ],
    body,
  )
}

// ------------------------------------------------------------- assertions --

fn verify_library(ctx: Ctx, files: List(String)) -> Nil {
  step("verifying " <> int.to_string(list.length(files)) <> " downloaded files")
  let show = show_dir(ctx)
  require(
    c.exists(platform.join(show, "tvshow.nfo")),
    "the show has no tvshow.nfo for Jellyfin",
  )
  require(has_archive(show), "the show has no ytdl-sub download archive")
  list.each(files, fn(file) {
    require(c.exists(stem(file) <> ".nfo"), "missing episode .nfo for " <> file)
    let #(duration, kinds) = probe(ctx, file)
    require(duration >. 1.0, "unplayable duration for " <> file)
    require(list.contains(kinds, "video"), "no video stream in " <> file)
    require(list.contains(kinds, "audio"), "no audio stream in " <> file)
    let id = video_id(ctx, file)
    require(download_history.is_youtube_id(id), "no YouTube ID for " <> file)
  })
  c.check_database(database(ctx))
  require(
    c.query_int(
      database(ctx),
      "SELECT count(*) FROM seen_videos WHERE downloaded=1",
    )
      == list.length(files),
    "the dashboard does not record every downloaded video",
  )
  let page = c.get_text(ctx.url <> "/")
  require(
    string.contains(page, ctx.label),
    "the dashboard does not list the channel",
  )
}

fn verify_jellyfin(
  ctx: Ctx,
  jellyfin: Jellyfin,
  files: List(String),
) -> List(Episode) {
  step("waiting for Jellyfin to index the episodes")
  let episodes = wait_for_index(jellyfin, files)
  let assert [first, ..] = episodes
  step("playing " <> first.name <> " through Jellyfin")
  let info =
    until_ok("Jellyfin playback info", fn() {
      jf(
        jellyfin,
        "POST",
        "/Items/" <> first.id <> "/PlaybackInfo?UserId=" <> jellyfin.user_id,
        Some(jellyfin.token),
        Some(json.object([])),
      )
    })
  require(
    body_field(info, ["MediaSources"], decode.list(decode.dynamic)) != [],
    "Jellyfin offers no media source",
  )
  let stream =
    jellyfin.url
    <> "/Videos/"
    <> first.id
    <> "/stream?static=true&ApiKey="
    <> jellyfin.api_key
  decode_media(ctx, stream, "direct stream")
  let hls =
    jellyfin.url
    <> "/Videos/"
    <> first.id
    <> "/master.m3u8?MediaSourceId="
    <> first.id
    <> "&VideoCodec=h264&AudioCodec=aac&TranscodingMaxAudioChannels=2&SegmentContainer=ts&PlaySessionId=vp-lifecycle-hls&DeviceId=vp-lifecycle&ApiKey="
    // Jellyfin 12 only accepts ApiKey (not the legacy api_key) on HLS
    // playlists; the signed-in user's token acts as a real player would.
    <> jellyfin.token
  decode_media(ctx, hls, "transcoded HLS stream")
  episodes
}

/// Watched episodes are deleted on the next check, except while they play.
fn watched_rotation(ctx: Ctx, jellyfin: Jellyfin, episodes: List(Episode)) {
  let assert [playing, watched, ..] = episodes
  step(
    "watched rotation: "
    <> watched.name
    <> " watched, "
    <> playing.name
    <> " watched but playing",
  )
  // Resolve IDs while the episode metadata still exists.
  let watched_id = video_id(ctx, watched.path)
  report_playback(jellyfin, playing, "/Sessions/Playing")
  mark_played(jellyfin, playing)
  mark_played(jellyfin, watched)
  run_check(ctx, "/subscriptions/poll")
  require(
    !c.exists(watched.path |> platform.normalize_path),
    "the watched episode was not removed: " <> watched.path,
  )
  require(
    !list.any(
      c.names(platform.dirname(platform.normalize_path(watched.path))),
      fn(name) {
        string.starts_with(name, platform.basename(stem(watched.path)) <> ".")
      },
    ),
    "the watched episode left sidecar files behind",
  )
  require(
    c.exists(platform.normalize_path(playing.path)),
    "an episode that is playing was deleted",
  )
  require(
    download_history.known_ids(ctx.state)
      |> result.unwrap([])
      |> list.contains(watched_id),
    "the removed video is not in the completion ledger",
  )
  step("stopping playback of " <> playing.name)
  report_playback(jellyfin, playing, "/Sessions/Playing/Stopped")
  mark_played(jellyfin, playing)
  run_check(ctx, "/subscriptions/poll")
  require(
    !c.exists(platform.normalize_path(playing.path)),
    "the watched episode was not removed after playback stopped",
  )
  require(
    !c.exists(platform.normalize_path(watched.path)),
    "a removed watched episode was downloaded again",
  )
  wait_for_index(jellyfin, media_files(ctx))
  Nil
}

/// Shrinking the window removes exactly the older episodes; widening it again
/// must not bring them back.
fn age_rotation(ctx: Ctx, jellyfin: Jellyfin) -> Nil {
  let days = 1
  let #(now, _) =
    timestamp.system_time() |> timestamp.to_unix_seconds_and_nanoseconds
  let cutoff = now - now % 86_400 - days * 86_400
  let before = media_files(ctx)
  let #(expired, kept) =
    list.partition(before, fn(file) {
      case ytdl_sub.to_discovered_video(library_dir(ctx), file).published_at {
        Some(published) -> published < cutoff
        None -> False
      }
    })
  step(
    "age rotation: window "
    <> int.to_string(days)
    <> " day(s) expires "
    <> int.to_string(list.length(expired))
    <> ", keeps "
    <> int.to_string(list.length(kept)),
  )
  require(expired != [], "no episode is old enough to test age rotation")
  let expired_ids = list.map(expired, video_id(ctx, _))
  save_settings(ctx, days, True)
  run_check(ctx, "/subscriptions/poll")
  let after = media_files(ctx) |> list.map(key) |> list.sort(string.compare)
  require(
    after == kept |> list.map(key) |> list.sort(string.compare),
    "age rotation removed the wrong files: " <> string.inspect(after),
  )
  require(has_archive(show_dir(ctx)), "age rotation removed the archive")
  let ledger = download_history.known_ids(ctx.state) |> result.unwrap([])
  list.each(expired_ids, fn(id) {
    require(
      list.contains(ledger, id),
      "an expired video is not in the completion ledger",
    )
  })
  require(
    c.query_int(
      database(ctx),
      "SELECT count(*) FROM seen_videos WHERE downloaded=1",
    )
      == list.length(kept),
    "the dashboard still lists expired videos",
  )
  step("re-widening the window; expired videos must not return")
  save_settings(ctx, 0, True)
  run_check(ctx, "/subscriptions/poll")
  require(
    list.length(media_files(ctx)) == list.length(kept),
    "expired or watched videos were downloaded again",
  )
  wait_for_index(jellyfin, media_files(ctx))
  Nil
}

fn decode_media(ctx: Ctx, url: String, label: String) -> Nil {
  let output =
    run(
      tool(ctx, "ffmpeg.exe"),
      ["-nostdin", "-v", "error", "-t", "6", "-i", url, "-f", "null", "-"],
      240_000,
    )
  require(output.exit_code == 0, label <> " did not decode: " <> output.output)
  step("decoded 6 seconds of the " <> label)
}

fn probe(ctx: Ctx, file: String) -> #(Float, List(String)) {
  let output =
    run(
      tool(ctx, "ffprobe.exe"),
      [
        "-v",
        "error",
        "-show_entries",
        "format=duration:stream=codec_type",
        "-of",
        "json",
        file,
      ],
      60_000,
    )
  require(output.exit_code == 0, "ffprobe failed for " <> file)
  let decoder = {
    use kinds <- decode.field(
      "streams",
      decode.list(decode.at(["codec_type"], decode.string)),
    )
    use duration <- decode.subfield(["format", "duration"], decode.string)
    decode.success(#(duration, kinds))
  }
  let assert Ok(#(duration, kinds)) = json.parse(output.output, decoder)
    as output.output
  #(float.parse(duration) |> result.unwrap(0.0), kinds)
}

// ---------------------------------------------------------------- helpers --

fn media_files(ctx: Ctx) -> List(String) {
  c.files(show_dir(ctx))
  |> list.filter(fn(path) {
    list.any([".webm", ".mp4", ".mkv"], fn(extension) {
      string.ends_with(string.lowercase(path), extension)
    })
  })
}

fn has_archive(show: String) -> Bool {
  c.names(show)
  |> list.any(fn(name) {
    string.starts_with(name, ".ytdl-sub-")
    && string.ends_with(name, "-download-archive.json")
  })
}

fn video_id(ctx: Ctx, file: String) -> String {
  ytdl_sub.to_discovered_video(library_dir(ctx), platform.normalize_path(file)).video_id
}

fn library_dir(ctx: Ctx) -> String {
  let media = c.string_field(c.json_file(config_path(ctx)), "media_directory")
  platform.join(platform.normalize_path(media), "library")
}

fn show_dir(ctx: Ctx) -> String {
  platform.join(library_dir(ctx), ctx.label)
}

fn config_path(ctx: Ctx) -> String {
  platform.join(ctx.state, "windows-config.json")
}

fn database(ctx: Ctx) -> String {
  platform.join(ctx.state, "video_eater.db")
}

fn tool(ctx: Ctx, name: String) -> String {
  let release =
    c.string_field(
      c.json_file(platform.join(ctx.install, "installation.json")),
      "release_id",
    )
  platform.join(ctx.install, "releases/" <> release <> "/tools/" <> name)
}

fn stem(path: String) -> String {
  case string.split(path, ".") |> list.reverse {
    [_, ..rest] -> rest |> list.reverse |> string.join(".")
    [] -> path
  }
}

fn key(path: String) -> String {
  platform.path_key(platform.normalize_path(path))
}

fn windows_path(path: String) -> String {
  string.replace(platform.normalize_path(path), "/", "\\")
}

fn other_free_port(taken: Int) -> Int {
  let port = system.free_port()
  case port == taken {
    True -> other_free_port(taken)
    False -> port
  }
}

fn http(
  method: String,
  url: String,
  headers: List(#(String, String)),
  body: BitArray,
) -> system.HttpResponse {
  case system.request_with(method, url, headers, body, 120_000) {
    Ok(response) -> response
    Error(error) -> panic as { method <> " " <> url <> ": " <> error }
  }
}

fn success(response: system.HttpResponse) -> Bool {
  response.status >= 200 && response.status < 300
}

fn redirect_or_ok(response: system.HttpResponse) -> Bool {
  list.contains([200, 302, 303], response.status)
}

/// Retry while a freshly started server is still warming up.
fn until_ok(
  description: String,
  request: fn() -> system.HttpResponse,
) -> system.HttpResponse {
  until_ok_loop(description, request, system.monotonic_ms() + 120_000)
}

fn until_ok_loop(
  description: String,
  request: fn() -> system.HttpResponse,
  deadline: Int,
) -> system.HttpResponse {
  let response = request()
  case success(response), system.monotonic_ms() < deadline {
    True, _ -> response
    False, True -> {
      system.sleep(1000)
      until_ok_loop(description, request, deadline)
    }
    False, False ->
      panic as {
        description
        <> " failed with HTTP "
        <> int.to_string(response.status)
        <> ": "
        <> body_text(response)
      }
  }
}

fn body_text(response: system.HttpResponse) -> String {
  bit_array.to_string(response.body)
  |> result.unwrap("<binary>")
  |> string.slice(0, 600)
}

fn body_field(
  response: system.HttpResponse,
  path: List(String),
  decoder: decode.Decoder(a),
) -> a {
  case json.parse_bits(response.body, decode.at(path, decoder)) {
    Ok(value) -> value
    Error(_) ->
      panic as {
        "unexpected response for "
        <> string.join(path, ".")
        <> ": "
        <> body_text(response)
      }
  }
}

/// Re-encode a parsed JSON value so unknown config fields are preserved.
fn dynamic_json(value: Dynamic) -> json.Json {
  let decoder =
    decode.one_of(decode.map(decode.bool, json.bool), [
      decode.map(decode.int, json.int),
      decode.map(decode.float, json.float),
      decode.map(decode.string, json.string),
      decode.map(decode.list(decode.dynamic), fn(items) {
        json.array(items, dynamic_json)
      }),
      decode.map(decode.dict(decode.string, decode.dynamic), fn(fields) {
        fields
        |> dict.to_list
        |> list.map(fn(pair) { #(pair.0, dynamic_json(pair.1)) })
        |> json.object
      }),
    ])
  decode.run(value, decoder) |> result.unwrap(json.null())
}

/// Percent-encode everything except RFC 3986 unreserved characters.
fn encode(value: String) -> String {
  encode_bytes(bit_array.from_string(value), "")
}

fn encode_bytes(bytes: BitArray, encoded: String) -> String {
  case bytes {
    <<byte, rest:bytes>> -> {
      let piece = case unreserved(byte) {
        True -> bit_array.to_string(<<byte>>) |> result.unwrap("")
        False -> "%" <> string.pad_start(int.to_base16(byte), 2, "0")
      }
      encode_bytes(rest, encoded <> piece)
    }
    _ -> encoded
  }
}

fn unreserved(byte: Int) -> Bool {
  { byte >= 48 && byte <= 57 }
  || { byte >= 65 && byte <= 90 }
  || { byte >= 97 && byte <= 122 }
  || byte == 45
  || byte == 46
  || byte == 95
  || byte == 126
}

fn run(
  executable: String,
  arguments: List(String),
  timeout: Int,
) -> system.CommandResult {
  case system.run(executable, arguments, "", "", timeout) {
    Ok(output) -> output
    Error(error) -> panic as { executable <> ": " <> error }
  }
}

fn powershell(script: String, timeout: Int) -> system.CommandResult {
  run(
    platform.join(
      c.env("WINDIR"),
      "System32/WindowsPowerShell/v1.0/powershell.exe",
    ),
    [
      "-NoLogo",
      "-NoProfile",
      "-NonInteractive",
      "-ExecutionPolicy",
      "Bypass",
      "-EncodedCommand",
      utf16_base64("$ProgressPreference = 'SilentlyContinue'; " <> script),
    ],
    timeout,
  )
}

/// Start a long-running program detached from this process's pipes, which a
/// synchronous run would otherwise wait on, and return its process ID.
fn launch(executable: String, arguments: List(String)) -> Int {
  let argument_list = case arguments {
    [] -> ""
    _ ->
      " -ArgumentList "
      <> {
        arguments
        |> list.map(fn(argument) { quote("\"" <> argument <> "\"") })
        |> string.join(",")
      }
  }
  let output =
    powershell(
      "$p = Start-Process -FilePath "
        <> quote(windows_path(executable))
        <> argument_list
        <> " -WindowStyle Hidden -PassThru; $p.Id",
      60_000,
    )
  // PowerShell can interleave CLIXML progress records with stdout; the PID is
  // the only line that is a bare integer.
  let pid =
    string.split(output.output, "\n")
    |> list.filter_map(fn(line) { int.parse(string.trim(line)) })
    |> list.last
  case output.exit_code, pid {
    0, Ok(pid) -> pid
    _, _ -> panic as { "cannot launch " <> executable <> ": " <> output.output }
  }
}

fn quote(value: String) -> String {
  "'" <> string.replace(value, "'", "''") <> "'"
}

fn utf16_base64(script: String) -> String {
  string.to_utf_codepoints(script)
  |> list.fold(<<>>, fn(bytes, codepoint) {
    let value = string.utf_codepoint_to_int(codepoint)
    <<bytes:bits, value:16-little>>
  })
  |> bit_array.base64_encode(True)
}

fn read_or(path: String, fallback: String) -> String {
  simplifile.read(path) |> result.unwrap(fallback)
}

fn require(condition: Bool, message: String) -> Nil {
  case condition {
    True -> Nil
    False -> panic as message
  }
}

fn step(message: String) -> Nil {
  io.println("[lifecycle " <> system.utc_timestamp() <> "] " <> message)
}
