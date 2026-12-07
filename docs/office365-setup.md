# Office 365 meeting countdowns

Alarm Timer can read the rest of today's meetings from your Office 365 calendar through Microsoft Graph and add a countdown for each one, labeled with the meeting name. Syncing happens at launch, every 5 minutes, when the Mac wakes, and from **Office 365 → Sync Meetings Now**.

- All-day, cancelled, declined, tentative, unanswered and already-started meetings are skipped.
- Moved or renamed meetings update; cancelled ones disappear.
- If you stop a meeting's countdown, it won't come back on the next sync.
- The app only asks for `Calendars.ReadBasic`: read-only, and only meeting times, titles and responses (no meeting bodies or attachments). Your sign-in token is kept in the macOS Keychain.

## 1. Register the app with Microsoft (one time)

Microsoft requires every app that reads calendars to have an app registration. It's free and takes about five minutes.

1. Go to <https://entra.microsoft.com> (or portal.azure.com → **Microsoft Entra ID**) and sign in with your Office 365 account.
2. Open **App registrations** and choose **New registration**.
   - **Name:** Alarm Timer
   - **Supported account types:** pick *Accounts in this organizational directory only* (simplest for a work account), or *Accounts in any organizational directory and personal Microsoft accounts* if you want it to work with other accounts too.
   - **Redirect URI:** choose the platform **Public client/native (mobile & desktop)** and enter `alarmtimer://auth`.
   - Choose **Register**.
3. On the app's **Overview** page, copy the **Application (client) ID**. If you picked "this organizational directory only", also copy the **Directory (tenant) ID**.
4. Open **API permissions** → **Add a permission** → **Microsoft Graph** → **Delegated permissions**, then add **Calendars.ReadBasic**. (`User.Read` is there by default; leave it.)
   - If your company requires admin approval for apps, there will be a **Grant admin consent** button, or sign-in will say *Need admin approval*. In that case, ask your IT admin to approve the app. This is the most common blocker for work accounts.

If you can't create app registrations at all, your IT admin can create one for you with the settings above and send you the IDs.

## 2. Connect the app

1. Right-click the menu bar icon (or the timer window) → **Office 365** → **Connect Office 365…**
2. Paste the **Application (client) ID**. For **Tenant**, enter the **Directory (tenant) ID** if your registration is for your organization only. Otherwise leave it as `common`.
3. Sign in with Microsoft in the window that opens and accept the calendar permission.

Meeting countdowns show up as **Meeting · 2:00 PM** with the meeting name underneath.

To change the IDs later use **Office 365 → App Registration…**. To sign out use **Office 365 → Disconnect**, which also removes upcoming meeting countdowns.

## Troubleshooting

The **Office 365** menu shows the last sync result, or the error if a sync failed.

| Message | What to do |
|---|---|
| `AADSTS700016` application not found | The client ID or tenant is wrong. Check **App Registration…**. |
| `AADSTS50011` redirect URI mismatch | The redirect URI must be exactly `alarmtimer://auth` under *Public client/native*. |
| `AADSTS50194` / not configured as multi-tenant | Your registration is single-tenant. Enter the Directory (tenant) ID instead of `common`. |
| *Need admin approval* | Your organization requires an admin to consent to the app. |
| Asked for the keychain password after an update | Locally built copies are signed fresh on every build, so macOS asks again. Choose **Always Allow** only right after you've installed a new build yourself; if it asks out of the blue, choose **Deny**. |
| Signed out after updating to the Calendars.ReadBasic version | The permission changed, so Microsoft asks once more. Sign in again from the Office 365 menu. |
