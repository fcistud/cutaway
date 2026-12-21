// The few things to change when the app goes live. Mirrors ios/Cutaway/App/AppConfig.swift.

// The number in the app's App Store address once it's live (apps.apple.com/app/id1234567890).
// Until then, download buttons say "Coming soon" or point to the website.
export const APP_STORE_ID = "";
// Optional: the provider token from App Store Connect's campaign link generator (App Analytics, Campaigns).
// With it, every App Store link says where it was clicked, and App Analytics counts downloads per source.
export const PROVIDER_TOKEN = "";
// Opens the app if it is installed. Matches CFBundleURLSchemes in ios/project.yml.
export const APP_SCHEME = "cutaway";

/** The App Store page, tagged with a campaign name: letters and digits, 30 at most (Apple's limit). Empty before launch. */
export function appStoreLink(campaign) {
  if (!APP_STORE_ID) return "";
  const u = new URL(`https://apps.apple.com/app/id${APP_STORE_ID}`);
  u.searchParams.set("mt", "8");
  if (PROVIDER_TOKEN) {
    u.searchParams.set("pt", PROVIDER_TOKEN);
    u.searchParams.set("ct", String(campaign).replace(/[^a-z0-9]/gi, "").slice(0, 30));
  }
  return u.toString();
}

/** Where this visit came from: ?from= in the address (QR codes on share cards, the app's "Tell a friend",
 *  posts you tag yourself, like ?from=reddit), or else the page itself. */
export function campaignFor(page) {
  const from = new URLSearchParams(location.search).get("from");
  return from && /^[a-z0-9]{1,30}$/i.test(from) ? from.toLowerCase() : page;
}
