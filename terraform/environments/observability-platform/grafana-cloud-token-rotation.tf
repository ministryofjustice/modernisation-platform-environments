locals {
  # PDC and CP3 rotate on the first normal apply in the last 30 days of a 60-day lifetime.
  gc_token_lifetime  = "1440h"
  gc_rotation_window = "720h"
}
