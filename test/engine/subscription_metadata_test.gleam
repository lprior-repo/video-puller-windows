import engine/subscription_metadata
import gleam/string
import gleeunit
import gleeunit/should

pub fn main() {
  gleeunit.main()
}

pub fn recent_preset_keeps_metadata_and_requests_english_srt_test() {
  let block = subscription_metadata.preset_block(14)
  block |> string.contains("after: \"today-14days\"") |> should.be_true()
  block |> string.contains("breaks: True") |> should.be_true()
  block |> string.contains("type: upload_date") |> should.be_true()
  block |> string.contains("subtitles_type: srt") |> should.be_true()
  block |> string.contains("embed_subtitles: True") |> should.be_true()
  block
  |> string.contains("languages: [\"en\", \"en-orig\", \"en-US\", \"en-GB\"]")
  |> should.be_true()
  // en.* would also match auto-translated tracks such as en-es
  block |> string.contains("\"en.*\"") |> should.be_false()
  block |> string.contains("\".*-orig\"") |> should.be_false()
  block
  |> string.contains("allow_auto_generated_subtitles: True")
  |> should.be_true()
  block
  |> string.contains("{episode_file_path}.{lang}.{subtitles_ext}")
  |> should.be_true()
  block |> string.contains("languages: [\"all\"]") |> should.be_false()
}

pub fn unrestricted_preset_omits_date_filter_test() {
  let block = subscription_metadata.preset_block(0)
  block |> string.contains("date_range:") |> should.be_false()
  block |> string.contains("subtitles:") |> should.be_true()
}

pub fn episode_title_override_uses_raw_video_title_test() {
  subscription_metadata.overrides_block()
  |> string.contains("episode_title: \"{title}\"")
  |> should.be_true()
}

pub fn episode_title_limit_keeps_every_file_within_windows_path_test() {
  let library = "C:/Users/Mom/Videos/VideoPuller/library"
  let work =
    "C:/Users/Mom/AppData/Local/VideoPuller/state/ytdl-sub/parallel/0123456789ABCDEF/w"
  let label = "Kurzgesagt - In a Nutshell"
  let limit =
    subscription_metadata.episode_title_limit([library, work], [label])
  // The longest file: working folder, show, season, prefix, title, suffix.
  let longest =
    string.length(work)
    + 1
    + string.length(label)
    + string.length("/Season 2026/")
    + string.length("s2026.e112801 - ")
    + limit
    + string.length(".f251.webm.part-Frag12345.part")
  { longest <= 259 } |> should.be_true()
  { limit >= 60 } |> should.be_true()
}

pub fn episode_title_limit_is_bounded_for_extreme_paths_test() {
  subscription_metadata.episode_title_limit([string.repeat("d", 300)], ["x"])
  |> should.equal(20)
  subscription_metadata.episode_title_limit(["C:/v"], ["x"])
  |> should.equal(120)
}

pub fn episode_file_name_caps_only_the_file_title_test() {
  let block = subscription_metadata.episode_file_name_block(57)
  block
  |> should.equal(
    "    episode_file_name: \"s{season_number_padded}.e{episode_number_padded} - {%slice(title_sanitized, 0, 57)}\"\n",
  )
  // The media server title stays the full video title
  subscription_metadata.overrides_block()
  |> string.contains("{title}")
  |> should.be_true()
}

pub fn restricted_filter_passes_missing_availability_metadata_test() {
  let enabled = subscription_metadata.restricted_filter_block(True)
  enabled
  |> string.contains(
    "availability !=? premium_only & availability !=? subscriber_only",
  )
  |> should.be_true()
  let disabled = subscription_metadata.restricted_filter_block(False)
  disabled |> should.equal("")
}
