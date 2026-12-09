import { App } from "@capacitor/app";

const CALLBACK_SCHEME = "ng.corpslodge.finder:";
const CALLBACK_HOST = "auth";
let lastHandledUrl = "";

async function handleAuthCallback(rawUrl) {
  if (!rawUrl || rawUrl === lastHandledUrl) return;
  let callback;
  try {
    callback = new URL(rawUrl);
  } catch (_) {
    return;
  }
  if (callback.protocol !== CALLBACK_SCHEME || callback.hostname !== CALLBACK_HOST) return;
  lastHandledUrl = rawUrl;

  const client = window.NYSC_SUPABASE;
  if (!client) {
    window.dispatchEvent(new CustomEvent("nysc-auth-complete", {
      detail: { error: "The secure sign-in service is not available. Reopen the app and try again." }
    }));
    return;
  }

  try {
    const description = callback.searchParams.get("error_description") || callback.searchParams.get("error");
    if (description) throw new Error(description);

    const code = callback.searchParams.get("code");
    if (code) {
      const result = await client.auth.exchangeCodeForSession(code);
      if (result.error) throw result.error;
    } else {
      const hash = new URLSearchParams(callback.hash.replace(/^#/, ""));
      const accessToken = hash.get("access_token");
      const refreshToken = hash.get("refresh_token");
      if (!accessToken || !refreshToken) {
        throw new Error("The email confirmation link is incomplete or has expired. Request a new confirmation email.");
      }
      const result = await client.auth.setSession({
        access_token: accessToken,
        refresh_token: refreshToken
      });
      if (result.error) throw result.error;
    }

    const sessionResult = await client.auth.getSession();
    if (sessionResult.error) throw sessionResult.error;
    if (!sessionResult.data.session) {
      throw new Error("Email confirmation was not completed. Please request a new confirmation email.");
    }
    window.dispatchEvent(new CustomEvent("nysc-auth-complete", {
      detail: { userId: sessionResult.data.session.user.id }
    }));
  } catch (error) {
    window.dispatchEvent(new CustomEvent("nysc-auth-complete", {
      detail: { error: error && error.message ? error.message : "Email confirmation failed. Please try again." }
    }));
  }
}

App.addListener("appUrlOpen", event => handleAuthCallback(event.url));
App.getLaunchUrl().then(result => {
  if (result && result.url) handleAuthCallback(result.url);
}).catch(error => {
  console.warn("Could not read the app launch URL:", error);
});
