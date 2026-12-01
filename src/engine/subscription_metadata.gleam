/// Additional options for the ytdl-sub Plex subscription preset.
///
/// Keep these as preset fragments so the subscription generator can append
/// them after the preset's defaults without replacing its artwork, chapters,
/// thumbnails, or embedded video tags.
import gleam/int
import gleam/list
import gleam/string

/// Build a recent-upload date window. A zero or negative value leaves the
/// preset unrestricted, which is how the full-history backfill is configured.
pub fn preset_block(days: Int) -> String {
  let date_range = case days > 0 {
    True ->
      "  date_range:\n"
      <> "    after: \"today-"
      <> int.to_string(days)
      <> "days\"\n"
      <> "    breaks: True\n"
      <> "    type: upload_date\n"
    False -> ""
  }

  date_range
  <> "  subtitles:\n"
  <> "    subtitles_name: \"{episode_file_path}.{lang}.{subtitles_ext}\"\n"
  <> "    subtitles_type: srt\n"
  <> "    embed_subtitles: True\n"
  // Exact English tracks only. A pattern such as en.* also matches YouTube's
  // auto-translated tracks (en-es, en-ar, ...): one request each, about twenty
  // per video, which triggers HTTP 429. Matching every *-orig track similarly
  // fetches captions for translated audio tracks and can exhaust a poll.
  <> "    languages: [\"en\", \"en-orig\", \"en-US\", \"en-GB\"]\n"
  <> "    allow_auto_generated_subtitles: True\n"
}

/// Keep Plex episode titles equal to the source video title. Date and channel
/// metadata are retained in their dedicated Plex fields by the base preset.
pub fn overrides_block() -> String {
  "    episode_title: \"{title}\"\n"
}

/// Windows rejects paths over 259 characters unless the machine-wide
/// LongPathsEnabled opt-in is set, which a per-user install cannot change.
const max_windows_path = 259

/// "s2026.e112801 - " in front of every episode file name.
const episode_prefix_length = 16

/// "/Season 2026/" between the show folder and the episode file.
const season_directory_length = 13

/// The longest companion name written beside an episode: yt-dlp fragments
/// and partial downloads (".f251.webm.part", ".part-Frag123"), captions
/// (".en-orig.srt"), thumbnails and ".info.json".
const suffix_reserve = 32

/// Title characters an episode file name can hold so every file ytdl-sub
/// writes under any of `directories` (the library and its working folder) for
/// any show in `labels` stays within the Windows path limit. Bounded so names
/// stay readable when the folders are very deep and never exceed 120.
pub fn episode_title_limit(
  directories: List(String),
  labels: List(String),
) -> Int {
  let longest = fn(values: List(String)) {
    list.fold(values, 0, fn(acc, value) { int.max(acc, string.length(value)) })
  }
  let available =
    max_windows_path
    - longest(directories)
    - 1
    - longest(labels)
    - season_directory_length
    - episode_prefix_length
    - suffix_reserve
  int.clamp(available, 20, 120)
}

/// Cap only the title part of the episode file name. The episode title shown
/// in the media server stays the complete video title.
pub fn episode_file_name_block(title_limit: Int) -> String {
  "    episode_file_name: \"s{season_number_padded}.e{episode_number_padded} - {%slice(title_sanitized, 0, "
  <> int.to_string(title_limit)
  <> ")}\"\n"
}

/// Exclude subscriber and premium-only videos before download attempts.
///
/// The optional comparison marker lets entries without availability metadata
/// pass, preserving public and unlisted videos. Keep this in the match_filters
/// plugin so it composes with the preset date-range plugin.
pub fn restricted_filter_block(skip_restricted: Bool) -> String {
  case skip_restricted {
    True ->
      "  match_filters:\n"
      <> "    filters:\n"
      <> "      - \"availability !=? premium_only & availability !=? subscriber_only\"\n"
    False -> ""
  }
}
