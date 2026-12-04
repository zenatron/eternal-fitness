import { headers } from "next/headers";
import { auth } from "@/lib/authConfig";
import { bearerFrom, deviceFromToken } from "@/lib/deviceTokens";

export { handlers, auth, signIn, signOut } from "@/lib/authConfig";

/**
 * The signed-in user: the iOS app's device token when the request carries
 * one, else the web session cookie.
 */
export async function getUserId(): Promise<string | null> {
  const device = await currentDevice();
  if (device) return device.userId;
  const session = await auth();
  return session?.user?.id ?? null;
}

/**
 * The device token's owner and row, or null for cookie and anonymous
 * requests. A revoked token is null too, and the request falls through to
 * the cookie check, which an app request does not have.
 */
export async function currentDevice(): Promise<{ userId: string; deviceId: string } | null> {
  let authorization: string | null = null;
  try {
    authorization = (await headers()).get("authorization");
  } catch {
    return null; // outside a request (scripts, tests)
  }
  const token = bearerFrom(authorization);
  return token ? deviceFromToken(token) : null;
}
