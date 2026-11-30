// Build with -fblocks -Iyina -Ideps/include and the bundled libmpv.
// Pass a two-track fixture (440 Hz sine at -18 and -38 dBFS peak) and two WAV output paths.
#include "AudioGainScan.h"
#include <assert.h>

static void render(const char *file, const char *output, double gain) {
  mpv_handle *mpv = mpv_create();
  assert(mpv);
  const char *options[][2] = {{"config","no"},{"load-scripts","no"},{"vid","no"},{"ao","pcm"},
                             {"ao-pcm-file",output},{"pause","yes"},{"aid","1"},{"audio-format","s16"}};
  for (size_t i = 0; i < sizeof(options)/sizeof(options[0]); ++i)
    assert(mpv_set_option_string(mpv, options[i][0], options[i][1]) >= 0);
  assert(mpv_initialize(mpv) >= 0);
  const char *load[] = {"loadfile", file, NULL};
  assert(mpv_command(mpv, load) >= 0);
  for (;;) {
    mpv_event *e = mpv_wait_event(mpv, 5);
    assert(e->event_id != MPV_EVENT_NONE);
    if (e->event_id == MPV_EVENT_FILE_LOADED) {
      assert(mpv_set_property(mpv, "file-local-options/volume-gain", MPV_FORMAT_DOUBLE, &gain) >= 0);
      assert(mpv_set_property_string(mpv, "pause", "no") >= 0);
    }
    if (e->event_id == MPV_EVENT_END_FILE) break;
  }
  mpv_terminate_destroy(mpv);
}

int main(int argc, char **argv) {
  assert(argc == 4);
  __block int percent = -1;
  double gain = YINAMeasureAudioGain(argv[1], 1, ^bool{ return false; }, ^(int value){ assert(value > percent); percent = value; });
  assert(percent >= 0);
  double quieter = YINAMeasureAudioGain(argv[1], 2, ^bool{ return false; }, NULL);
  assert(gain > 5 && gain < 6.5 && quieter == 12);
  assert(isnan(YINAMeasureAudioGain(argv[1], 1, ^bool{ return true; }, NULL)));
  // A quiet bed with a full-scale transient has no room for a static boost.
  double transient = YINAMeasureAudioGain(
    "av://lavfi:aevalsrc=if(between(t\\,1\\,1.01)\\,0.99\\,0.01)*sin(2*PI*440*t):d=4",
    1, ^bool{ return false; }, NULL);
  assert(transient == 0);
  render(argv[1], argv[2], 0);
  render(argv[1], argv[3], gain);
  double before = YINAMeasureAudioGain(argv[2], 1, ^bool{ return false; }, NULL);
  double after = YINAMeasureAudioGain(argv[3], 1, ^bool{ return false; }, NULL);
  assert(fabs(before - gain) < 0.1 && after < 0.1);
  printf("selected track gains %.2f and %.2f dB\n", gain, quieter);
}
