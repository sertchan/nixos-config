select(.nvme_smart_health_information_log != null)
| .nvme_smart_health_information_log as $h
| "{device=\"\($d)\"}" as $l
| "stella_nvme_written_bytes_total\($l) \($h.data_units_written * 512000)",
  "stella_nvme_read_bytes_total\($l) \($h.data_units_read * 512000)",
  "stella_nvme_percentage_used\($l) \($h.percentage_used)",
  "stella_nvme_available_spare_percent\($l) \($h.available_spare)",
  "stella_nvme_media_errors_total\($l) \($h.media_errors)",
  "stella_nvme_error_log_entries_total\($l) \($h.num_err_log_entries)",
  (.nvme_error_information_log.table[0]? // empty
    | "stella_nvme_last_error_code\($l) \(.status_field.status_code_type * 256 + .status_field.status_code)",
      "stella_nvme_last_error_queue\($l) \(.submission_queue_id)")
