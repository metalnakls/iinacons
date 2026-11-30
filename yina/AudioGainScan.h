#pragma once

#include <mpv/client.h>
#include <stdbool.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

// A separate silent decoder measures the selected track without seeking or
// changing the playback decoder. The caller runs this on a utility queue.
static inline double YINAMeasureAudioGain(const char *path, int64_t aid, bool (^cancelled)(void),
                                          void (^progress)(int)) {
  double gain = NAN;
  mpv_handle *reader = mpv_create();
  if (!reader) return gain;
  const char *options[][2] = {
    {"config", "no"}, {"load-scripts", "no"}, {"resume-playback", "no"},
    {"vid", "no"}, {"sid", "no"}, {"audio-display", "no"}, {"audio-file-auto", "no"},
    {"untimed", "yes"}, {"ao", "null"}, {"ao-null-untimed", "yes"}, {"keep-open", "yes"},
    {"af", "@measure:lavfi=[ebur128=metadata=1:peak=true]"}
  };
  for (size_t i = 0; i < sizeof(options) / sizeof(options[0]); ++i) {
    if (mpv_set_option_string(reader, options[i][0], options[i][1]) < 0) goto finish;
  }
  char track[32];
  snprintf(track, sizeof(track), "%lld", (long long)aid);
  if (mpv_set_option_string(reader, "aid", track) < 0 || mpv_initialize(reader) < 0) goto finish;
  mpv_observe_property(reader, 1, "eof-reached", MPV_FORMAT_FLAG);
  if (progress) mpv_observe_property(reader, 3, "percent-pos", MPV_FORMAT_DOUBLE);
  int lastPercent = -1;
  const char *load[] = {"loadfile", path, NULL};
  if (mpv_command_async(reader, 2, load) < 0) goto finish;
  while (!cancelled()) {
    mpv_event *event = mpv_wait_event(reader, 0.1);
    if (event->event_id == MPV_EVENT_END_FILE || event->event_id == MPV_EVENT_SHUTDOWN ||
        (event->event_id == MPV_EVENT_COMMAND_REPLY && event->error < 0)) break;
    if (event->event_id != MPV_EVENT_PROPERTY_CHANGE) continue;
    mpv_event_property *property = event->data;
    if (event->reply_userdata == 3 && property->format == MPV_FORMAT_DOUBLE && property->data) {
      double value = *(double *)property->data;
      if (isfinite(value)) {
        int percent = (int)fmin(99, fmax(0, value));
        if (percent > lastPercent) { lastPercent = percent; progress(percent); }
      }
      continue;
    }
    if (event->reply_userdata != 1 || property->format != MPV_FORMAT_FLAG || !*(int *)property->data) continue;
    char *integrated = mpv_get_property_string(reader, "af-metadata/measure/by-key/lavfi.r128.I");
    char *truePeak = mpv_get_property_string(reader, "af-metadata/measure/by-key/lavfi.r128.true_peak");
    if (integrated && truePeak) {
      double loudness = strtod(integrated, NULL), peak = strtod(truePeak, NULL);
      if (isfinite(loudness) && isfinite(peak) && peak > 0 && loudness > -70) {
        // Normalize up to -16 LUFS while retaining 1 dB of true-peak headroom.
        gain = fmax(0, fmin(12, fmin(-16 - loudness, -1 - 20 * log10(peak))));
      }
    }
    mpv_free(integrated);
    mpv_free(truePeak);
    break;
  }
finish:
  mpv_terminate_destroy(reader);
  return gain;
}
