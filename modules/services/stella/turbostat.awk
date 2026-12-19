BEGIN {
  FS = "\t"
  prom_tmp = "/run/stella-metrics/cpu.prom.tmp"
  prom_dst = "/run/stella-metrics/cpu.prom"
  raw_tmp = "/run/hostmetrics-cpu/turbostat.tmp"
  raw_dst = "/run/hostmetrics-cpu/turbostat"
}
function v(k) { return (k in h) ? $(h[k]) : "" }
function p(name, x) {
  if (x ~ /^[0-9.]+$/) {
    printf "%s %s\n", name, x > prom_tmp
    wrote = 1
  }
}
$0 ~ /Bzy_MHz/ {
  header = $0
  delete h
  for (i = 1; i <= NF; i++) h[$i] = i
  next
}
header != "" && NF >= 2 && $1 ~ /^[0-9.-]+$/ {
  printf "%s\n%s\nat %d\n", header, $0, systime() > raw_tmp
  close(raw_tmp)

  wrote = 0
  p("stella_cpu_busy_mhz", v("Bzy_MHz"))
  p("stella_cpu_package_power_limited_percent", v("PKG_%"))
  p("stella_cpu_package_c2_percent", v("Pkg%pc2"))
  deep = ""
  for (k in h) if (k ~ /^Pk(g)?%pc([6-9]|10)$/ && $(h[k]) ~ /^[0-9.]+$/) deep += $(h[k])
  if (deep != "") p("stella_cpu_package_deep_idle_percent", sprintf("%.2f", deep))
  best = -1
  for (k in h) if (k ~ /^CPU%c[0-9]+$/) {
    n = substr(k, 6) + 0
    if (n > best) { best = n; bk = k }
  }
  if (best >= 0) p("stella_cpu_core_deepest_idle_percent", $(h[bk]))
  p("stella_cpu_uncore_mhz", v("UncMHz"))
  p("stella_cpu_llc_hit_percent", v("LLC%hit"))
  if (v("LLCMRPS") ~ /^[0-9.]+$/) p("stella_cpu_llc_references_per_second", sprintf("%.0f", v("LLCMRPS") * 1000000))
  if (v("GFX%rc6") ~ /^[0-9.]+$/) p("stella_gpu_busy_percent", sprintf("%.2f", 100 - v("GFX%rc6")))
  p("stella_gpu_mhz", v("GFXMHz"))

  if (wrote) {
    close(prom_tmp)
    system("mv " raw_tmp " " raw_dst " && mv " prom_tmp " " prom_dst)
  } else {
    system("mv " raw_tmp " " raw_dst)
  }
}
