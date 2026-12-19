BEGIN {
  FS = ","
  name["rcs"] = "render"
  name["vcs"] = "video"
  name["vecs"] = "video_enhance"
  name["bcs"] = "copy"
  name["ccs"] = "compute"
  out = "/run/stella-metrics/perf.prom.tmp"
  dest = "/run/stella-metrics/perf.prom"
}
function flush(span,    c, pct, wrote) {
  if (span <= 0) return
  wrote = 0
  for (c in busy) {
    if (c in name) {
      pct = busy[c] / (span * 1e9) * 100
      if (pct > 100) pct = 100
      printf "stella_gpu_%s_busy_percent %.2f\n", name[c], pct > out
      wrote = 1
    }
  }
  if (seen_rd) {
    printf "stella_memory_read_bytes_per_second %.0f\n", rd * 1048576 / span > out
    wrote = 1
  }
  if (seen_wr) {
    printf "stella_memory_write_bytes_per_second %.0f\n", wr * 1048576 / span > out
    wrote = 1
  }
  if (seen_ins) {
    printf "stella_cpu_instructions_total %.0f\nstella_cpu_cycles_total %.0f\n", ins, cyc > out
    wrote = 1
  }
  if (wrote) {
    close(out)
    system("mv " out " " dest)
  }
  delete busy
  rd = 0; wr = 0; seen_rd = 0; seen_wr = 0
}
$1 ~ /^ *[0-9.]+$/ && $2 ~ /^ *[0-9.]+$/ {
  t = $1 + 0
  if (t != cur) {
    flush(cur - last)
    last = cur
    cur = t
  }
  ev = $4
  if (ev ~ /-busy/) {
    split(ev, a, "/")
    e = a[2]
    sub(/-busy$/, "", e)
    c = e
    sub(/[0-9]+$/, "", c)
    if ($2 + 0 > busy[c]) busy[c] = $2 + 0
  } else if (ev ~ /data_read/ && $3 ~ /MiB/) {
    rd += $2
    seen_rd = 1
  } else if (ev ~ /data_write/ && $3 ~ /MiB/) {
    wr += $2
    seen_wr = 1
  } else if (ev ~ /instructions/) {
    ins += $2
    seen_ins = 1
  } else if (ev ~ /cycles/) {
    cyc += $2
  }
}
