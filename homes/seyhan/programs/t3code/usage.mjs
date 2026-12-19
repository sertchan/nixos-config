import { execFile } from "node:child_process";
import { realpath } from "node:fs/promises";
import { promisify } from "node:util";

export function parseAgyUsage(text) {
  const { status, command } = JSON.parse(text);
  if (status !== "SUCCESS" || command?.name !== "usage" || !Array.isArray(command.data?.groups)) return;
  const groups = command.data.groups.map(group => ({
    displayName: group?.name,
    buckets: (Array.isArray(group?.buckets) ? group.buckets : []).filter(bucket =>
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
  let configuredPath;
  let executablePath;
  try {
    [configuredPath, executablePath] = await Promise.all([
      realpath(configured),
      realpath(executable),
    ]);
  } catch {
    return;
  }
  if (configuredPath !== executablePath) return;
  const { stdout } = await promisify(execFile)(executablePath, ["usage", "--json"], {
    timeout: 10000,
    killSignal: "SIGKILL",
    maxBuffer: 262144,
  });
  return parseAgyUsage(stdout);
}
