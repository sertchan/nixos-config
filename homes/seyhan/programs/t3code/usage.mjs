import { execFile } from "node:child_process";
import { realpath } from "node:fs/promises";
import { promisify } from "node:util";

export function parseAgyUsage(text) {
  const { status, command } = JSON.parse(text);
  if (status !== "SUCCESS" || command?.name !== "usage") return;
  const groups = command.data.groups.map(({ name, buckets }) => ({
    displayName: name,
    buckets: buckets.filter(bucket =>
      typeof bucket?.id === "string" && bucket.id.trim() &&
      Number.isFinite(bucket.remaining_fraction) &&
      bucket.remaining_fraction >= 0 && bucket.remaining_fraction <= 1 &&
      !bucket.disabled
    ).map(bucket => ({
      bucketId: bucket.id,
      displayName: bucket.name,
      description: bucket.description,
      window: bucket.window,
      remainingFraction: bucket.remaining_fraction,
      resetTime: bucket.reset_time,
    })),
  }));
  if (groups.some(group => group.buckets.length)) return { groups };
}

export async function readAgyUsage(configured, executable) {
  if (await realpath(configured) !== executable) return;
  const { stdout } = await promisify(execFile)(executable, ["usage", "--json"], {
    timeout: 10000,
    killSignal: "SIGKILL",
    maxBuffer: 262144,
  });
  return parseAgyUsage(stdout);
}
