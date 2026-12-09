/* Public client configuration for NYSC LODGE FINDER.
 * This publishable key is intended for browser/mobile use.
 * Database access is protected by PostgreSQL Row Level Security.
 * Never place a Supabase secret/service_role key in this file.
 */
(function () {
  var url = "https://kmjangxnsxpphvvukysg.supabase.co";
  var publishableKey = "sb_publishable_hscBJVxCe8-4O5-Y1BYAaQ_LalOcbNj";
  window.NYSC_SUPABASE_CONFIG = { url: url, publishableKey: publishableKey };
  window.NYSC_SUPABASE = null;
  if (window.supabase && typeof window.supabase.createClient === "function") {
    window.NYSC_SUPABASE = window.supabase.createClient(url, publishableKey, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, flowType: "pkce" }
    });
  } else {
    console.error("Supabase JS library did not load. Online services are unavailable.");
  }
})();
