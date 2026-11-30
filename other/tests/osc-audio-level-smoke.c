// Run with the libmpv and libavfilter shipped in deps. Audio output is discarded.
#include <mpv/client.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int measure(const char *source, int silent) {
  mpv_handle *mpv = mpv_create();
  if (!mpv) return 0;
  mpv_set_option_string(mpv, "config", "no");
  mpv_set_option_string(mpv, "ao", "null");
  mpv_set_option_string(mpv, "video", "no");
  const char *load[] = {"loadfile", source, NULL};
  const char *add[] = {"af", "add", "@yina-osc-level:lavfi=[astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level]", NULL};
  const char *remove[] = {"af", "remove", "@yina-osc-level", NULL};
  int ok = 0;
  if (mpv_initialize(mpv) >= 0 && mpv_command(mpv, load) >= 0 && mpv_command(mpv, add) >= 0) {
    for (int i = 0; i < 80 && !ok; ++i) {
      usleep(25000);
      char *s = mpv_get_property_string(mpv, "af-metadata/yina-osc-level/by-key/lavfi.astats.Overall.RMS_level");
      if (s) {
        double db = strtod(s, NULL);
        ok = silent ? (isinf(db) && db < 0) : (db > -25 && db < -15);
        if (ok) printf("%s RMS = %s dB\n", silent ? "silence" : "tone", s);
        mpv_free(s);
      }
    }
    ok = mpv_command(mpv, remove) >= 0 && ok;
  }
  mpv_terminate_destroy(mpv);
  return ok;
}

int main(void) {
  return measure("av://lavfi:sine=frequency=440:duration=4", 0) &&
         measure("av://lavfi:anullsrc=d=4", 1) ? 0 : 1;
}
