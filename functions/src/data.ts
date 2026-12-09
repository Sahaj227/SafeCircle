import { createHash } from "node:crypto";
import { HttpsError } from "firebase-functions/v2/https";
import { Timestamp } from "firebase-admin/firestore";
import type { Firestore } from "firebase-admin/firestore";

export function key(...parts: string[]): string {
  return createHash("sha256").update(JSON.stringify(parts)).digest("hex");
}

export function documentId(value: unknown): string {
  if (typeof value !== "string" || !/^[a-zA-Z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Invalid record identifier.");
  }
  return value;
}

export function iso(value: unknown): string | null {
  return value instanceof Timestamp ? value.toDate().toISOString() : null;
}

export async function limitPerMinute(db: Firestore, uid: string, operation: string, limit: number) {
  const minute = Math.floor(Date.now() / 60_000);
  const ref = db.collection("request_limits").doc(key(uid, operation));
  await db.runTransaction(async (tx) => {
    const record = await tx.get(ref);
    const count = record.get("minute") === minute ? Number(record.get("count")) : 0;
    if (count >= limit) throw new HttpsError("resource-exhausted", "Please wait a minute and try again.");
    tx.set(ref, { minute, count: count + 1 });
  });
}
