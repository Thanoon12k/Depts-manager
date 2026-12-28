# يومي · Yawmi

> 🌐 **Portfolio:** [see this project in my 3D portfolio](https://thanoon-pro.netlify.app/app/debts-book) · [all my work](https://thanoon-pro.netlify.app/)

Formerly "دفتر الدين" (Debts Book).

Android app for daily tasks, projects, shopping lists and shop accounts. When buying from local shops on credit, log each purchase (مسواك) and payment (تسديد) per shop,
see what you owe in total, and pay a shop off in one tap. When a shop's balance reaches zero its account
moves to the archive; any overpayment stays as credit in the new account.

- The 6-digit PIN is the book: no name, no sign-up. The same PIN opens the same book on any phone
  (the book's server code is derived from it); a different PIN is a different book. A new PIN asks
  before making a book; offline it can still start one, and it merges once the internet is back.
- The app locks again after an hour in the background.
- Works with no internet: every change is saved on the phone and waits in a queue (⏳ in the top bar),
  then uploads by itself when the internet is back. The ☁️ المزامنة card shows the queue.
- Manual mode: turn off ⚡ رفع تلقائي and changes stay queued until you push them. Tap ⏳ (or 📋 المعلقة)
  to see every pending operation, then upload them one by one or all at once.
- Changes from all phones with the same PIN merge.
- Server: Supabase RPCs `debts_push` / `debts_pull` over an append-only event log (`debts_book.events`),
  addressed by a hash of the PIN. Anyone who knows (or guesses) a PIN can open that book.

- Startup never sits on a blank screen: the splash shows at once, and if the saved data can't be read
  the app says so with a retry button. A book that can't be read is set aside, not lost.

Icon: `python3 tool/make_icon.py` draws `assets/icon.png`, the launcher mipmaps and the adaptive-icon layers.

```
flutter test
flutter build apk --release
```


## Local MCP for AI agents (1.10.0+14)

Update **all** phones on this book before using writes. Earlier versions ignore corrections and project removals. Upload pending operations first. The connector runs on the agent's computer, uses the existing sync service over HTTPS and opens no listening port. It works with local stdio MCP hosts. A cloud-only chat that accepts only remote URLs cannot start this program.

1. Install Node.js 22 or newer and clone this repository. No npm packages are needed. Keep mcp/ and lib/sync.dart together.
2. On the unlocked phone open **المزيد → ربط مساعد ذكي (MCP) → نسخ الرمز السري**. Transfer the code privately and clear your clipboard. Never paste it into chat or a tracked file.
3. In your local MCP host's private settings configure the following server. Adjust the absolute path. Use the host's secret storage for DEBTS_BOOK_CODE where supported.

```json
{
  "mcpServers": {
    "debts": {
      "command": "node",
      "args": ["D:/apps/Depts-manager/mcp/server.mjs"],
      "env": {
        "DEBTS_BOOK_CODE": "REPLACE_LOCALLY",
        "DEBTS_WRITE": "0"
      }
    }
  }
}
```

Restart the host. Try “اعرض مهام اليوم ورصيد الدكاكين”. Set DEBTS_WRITE to "1" and restart for CRUD. Enable host approval for every book_write. Try “أضف مهمة بعنوان مراجعة المشروع” then verify on the phone after sync. Remove the server configuration and restart to disconnect.

**Privacy.** The sync code grants full access to one book and has no independent revocation. Read-only is enforced by this connector only. Use trusted hosts. The agent provider may see returned records. The delete confirmation flag is supplied by the agent, so use the host's approval UI to enforce human review.

- book_read lists shops, shop_entries, people, person_entries, tasks, projects, cash, shopping, accounts or archive. Use id, parent, offset and limit for selection. Accounts show current balances. Closed history and carried credit are derived.
- work_report filters receipts, project costs and private expenses by project and/or date prefix.
- book_write takes the revision from the latest read. For example `{"section":"tasks","action":"create","revision":42,"data":{"title":"مراجعة المشروع"}}`. Update by id with only changed fields. Delete by id with confirm=true. Empty parent records before deleting. Settlement can move open entries into the archive. Deletion changes the current view and retains the sync history.
- All amounts are integer IQD. Times default to Baghdad. The connector sees only synced changes. Revision checks catch changes before a write but the existing sync RPC does not offer atomic compare-and-swap. Avoid simultaneous edits and check uncertain results before retrying.

Run `node --test mcp/server.test.mjs` from the repository root for offline tests.
