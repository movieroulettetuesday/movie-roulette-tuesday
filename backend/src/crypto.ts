export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export async function storedInstallHash(installHash: string, pepper: string): Promise<string> {
  return sha256Hex(installHash + pepper);
}

export async function bearerToStoredHash(secret: string, pepper: string): Promise<string> {
  const installHash = await sha256Hex(secret);
  return storedInstallHash(installHash, pepper);
}

export async function computeEtag(payload: string): Promise<string> {
  const hex = await sha256Hex(payload);
  return `"${hex.slice(0, 32)}"`;
}

export async function timingSafeEqualStrings(a: string, b: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [ha, hb] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(a)),
    crypto.subtle.digest("SHA-256", encoder.encode(b)),
  ]);
  const ua = new Uint8Array(ha);
  const ub = new Uint8Array(hb);
  let diff = 0;
  for (let i = 0; i < ua.length; i++) {
    diff |= (ua[i] ?? 0) ^ (ub[i] ?? 0);
  }
  return diff === 0;
}
