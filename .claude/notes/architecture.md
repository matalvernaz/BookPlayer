# Fork architecture notes

> **Status on the 6.0 base (October 2026 catch-up).** Jellyfin Quick Connect
> and Audiobookshelf SSO are upstream now (#1566, #1567) and live in upstream's
> code, not here. The other fork features are being re-ported onto 6.0 one
> slice at a time on `catchup/upstream-6.0`; until a feature's slice lands,
> its section below still describes the July `test/all-changes` code. Each
> slice updates its section. Ported so far: the Audiobookshelf Folders tab,
> share links, the provenance store and the library export fix (slice 1);
> Hummingbird (slice 2); SoundBooth (slice 3); progress sync for downloads
> (slice 4).

The upstream TortugaPower BookPlayer is a local-files audiobook player.
This fork adds the Hummingbird media-server client, the SoundBooth store,
extras for upstream's Jellyfin and Audiobookshelf clients, and a
share-extension web-URL importer on top of that base. Don't assume "local
files only" when reading the code.

## Media-server integrations

Media Servers (`MediaServersView`) lists only the accounts signed in, one row each naming its service
(`MediaServerAccountRow`), and offers every service once, in an Add Server menu with a line about each
(`IntegrationKind`'s order, `addMenuSummary`). A new service adds a case there, not a section. Each
server's library has the same toolbar (`IntegrationLibraryToolbar`): Back to the list, Connection
Details and Switch Library as buttons of their own. Jellyfin's and Audiobookshelf's tabs also share
their stack, that toolbar and the tab bar's hiding through `IntegrationLibraryTab`. Upstream's list has a section per service with its own
"Add Server" button; a merge of upstream's Media Servers changes keeps the fork's list.

They share the `MediaServerKind` enum
(`.jellyfin / .audiobookshelf / .hummingbird / .soundbooth`) that names a
downloaded book's source in the provenance store; see "Progress sync" for
how a downloaded book's position goes back to its server. A `.dodp` kind is
planned — see [dodp-direction.md](dodp-direction.md).

### Jellyfin (`BookPlayer/Jellyfin/`)

Connection screen, library browser, audiobook details, server-side
download. Browses audiobook collections drilling Library → Folder →
Audiobook, plus dedicated Author and Narrator views.

Filters items by `BaseItemDto.type == .audioBook`, which means it
expects Jellyfin **Books**-type libraries with audiobooks enabled.
Music-type libraries return `.audio`, not `.audioBook`, and won't
surface.

Quick Connect support for passwordless sign-in.

### Audiobookshelf (`BookPlayer/AudiobookShelf/`)

Connection screen, library browser, audiobook details, download.
Password **and** native SSO. The "Sign in with SSO" button on the
credentials step runs ABS's own OpenID Connect mobile flow
(`signInWithOIDC` in `AudiobookShelfConnectionService`): PKCE +
`ASWebAuthenticationSession` against `GET /auth/openid` with the
`bookplayer://oauth` redirect, then the `GET /auth/openid/callback`
exchange yields the same `user.token` the password path stores.
Server-side prerequisite: the ABS OIDC config must whitelist
`bookplayer://oauth` as a mobile redirect URI. OIDC-only servers now
work without keeping a `local` method active.

**Folders tab** (6.0 base): browses the library's on-disk folder tree,
built client-side from each item's `relPath` (ABS has no folder-browse
endpoint). The model is in `Shared/AudiobookShelf/` (6.0 moved it there):
`AudiobookShelfLibraryItem.Kind.folder`, its `relPath`, and the
`.folders(libraryID:path:)` source. The app view model fetches the whole
library (limit 0) per level through its `loadFolderItems` seam and groups
it in `folderLevelItems`: subfolders (book counts at any depth, a
stringsdict plural) first, then the books directly at that level, both in
`localizedStandardCompare` name order. `.folder` rows drill down through
the `.library` destination. Sort preferences are hidden for folder levels
and `sortItems` passes them through, so disk order survives a search.
Unlike 6.0's other fetches, the folder fetch keeps its handle only while
it's current (a cancelled fetch that still gets its answer stays silent
and leaves its replacement's handle alone) and treats `URLError.cancelled`
as a cancellation. Stream from a folder level goes through the same
`onStreamTapped` gate as everywhere else (paid streaming stays gated).
The tab title is upstream's `folders_title`.

### Hummingbird (`Shared/Hummingbird/`, `BookPlayer/Hummingbird/`)

Talks to one Hummingbird server (`cobdfamily/hummingbird`), which puts
NNELS behind a REST surface through its NNELS plugin. Since December 2026
the server is built in: `HummingbirdServer.url`
(`https://hummingbird.apps.blindhub.ca/`, COBD's work server) and the
reader only signs in to NNELS, named "NNELS" everywhere
(`HummingbirdServer.libraryName`; `IntegrationKind.hummingbird` keeps its
case name so stored kinds don't change). 6.0 base since slice 2; its
bookmark sync (reporter and puller) since slice 4, see "Progress sync".

**Where it lives.** The connection data, the library item,
`HummingbirdServer`, `HummingbirdSignInError` and
`HummingbirdConnectionService` are in `Shared/Hummingbird/` (both
frameworks, like 6.0's Jellyfin and ABS services) because 6.0's
`IntegrationConnectionStore` and `IntegrationConnectionPayload` are
internal to BookPlayerKit. The screens, the loan scanner and the
delete-return observer are in `BookPlayer/Hummingbird/`.

**Connections.** `IntegrationConnectionStore<HummingbirdConnectionData>`
under the July Keychain key `hummingbird_connection` and active-id key
`hummingbird_active_connection_id`, so July installs keep their sign-ins.
The stored shape is July's six keys (id, url, serverName, userName,
password, customHeaders): the store's `userID` (the user name), `token`
(`"user:password"`, so an empty password isn't dropped as unusable at
launch) and `selectedLibraryId` (always nil) are computed. Auth is HTTP
Basic on every request and nothing else: custom headers are no longer
sent (they were for a reader's own proxy in front of their own server).
Login credentials go in the POST body, never the URL. A 401/403 from a
saved connection is `sessionExpired`. Every call goes through an
injectable `IntegrationHTTPClient`.

**Moving old sign-ins.** `setup()` runs `HummingbirdBuiltInServerMove`:
every saved connection at a typed address moves to the built-in one
(`movedToTheBuiltInServer()`: same id, name and password, name "NNELS",
headers dropped), and one connection is kept per user name (the active
one, else the first). Rows move in place (`IntegrationConnectionStore.replace`),
never through `upsert`, which makes each row it saves the active one: a
move stopped half-way can't leave another account active. Every Hummingbird ran the
NNELS plugin, so a user name is an NNELS identity and an item id an NNELS
node id; a moved password that's wrong gets a 401 on first use, which is
the ordinary sign-in-again path. Books stored under a dropped duplicate
keep working: the move records dropped id → kept id under
`hummingbird_connection_aliases` BEFORE removing anything (a move cut off
half-way can't strand them), and every lookup by connection id goes
through `currentConnectionID(for:)`: the saved connection, file requests,
returns, bookmarks, and the loan scanner's "another copy is still on loan"
check, which compares resolved ids on both sides.

Several NNELS accounts can be saved (a family on one phone). An open
library belongs to the account it opened for: it closes when that account
stops being the active one (`HummingbirdLibraryViewModel.mustClose`), since
its download path uses the active account. A one-account
rule was tried and dropped: Media Servers' menu was the only gate, and
Sign In Again with another card number got round it.

**Passwords go to one place.** `createResourceDownloadRequest` attaches
Basic auth only when the resource URI is on the built-in server
(`HummingbirdServer.isOnTheServer`: https, same host ignoring case, port
443, no user or password in the URL); anything else is refused with
`urlMalformed`. The resource list comes from the server, so this keeps a
wrong or hostile link from carrying the card number and PIN anywhere else.
Hummingbird before 0.8.1 built those links from the request it saw, which
behind a proxy that didn't pass the scheme gave `http://` links; the
server sets `HUMMINGBIRD_PUBLIC_BASE_URL` to the built-in address.

**Sign-in.** `NNELSSignInView` / `NNELSSignInViewModel` on the shared
name-and-password form (`CredentialsSignInForm`, `CredentialsSignInModel`,
also used by DAISY Online), in `NNELSSignInSheet` from Media Servers, the
library's session-expired alert and the account details. The fields say
"Card number or username" and "PIN or password": patrons sign in with a
library card number and PIN, library staff with an NNELS username, and
NNELS works out the library from the card number, so there's no library
to pick. The user name is trimmed; the password is sent as typed (Basic
replays it every request). The server's refusals map to
`HummingbirdSignInError`: 401 wrong card number or PIN, 429 too many
tries (Retry-After, said in minutes), 503 too many sign-ins at once, 504
NNELS didn't answer (Hummingbird 0.8.0+, so an NNELS outage isn't said
as a wrong PIN). Account details (`NNELSAccountDetailsView`, on the
shared `CredentialsAccountDetailsView`) show the card number, sign in
again and log out. `MediaServersView` reads the service from the
`hummingbirdService` environment entry, so upstream's init and its call
sites are unchanged; `MainCoordinator` injects it at the root.

**Audio-format filter.** `HummingbirdLibraryItem.audioFormatIds` keeps
format ids 1, 2, 4, 10, 11, 13 (DAISY 2.02 / DAISY 3 / MP3 / EPUB 3
text+audio / DAISY 2.02 audio / DAISY 3 audio). The server stays
format-agnostic.

**Downloads** (`HummingbirdLibraryViewModel`). `/resources/{fmt}/{id}`
answers 503 + Retry-After while the server fetches the book; the poll
clamps Retry-After to 1...30 s and gives up after 20 minutes (injectable
sleeper and clock). The resource list and the file requests name the
connection the book was listed on, so switching servers during that wait
can't send one server's files with another's password. Non-audio
resources are dropped. One audio file is a pending download keyed by its
request URL (it lands wherever the download service saves it). Several
take a folder from `MediaServerDownloadFolders.reserveFolder` (shared with
share links): named after the title, "Dune 2" on a clash, recorded as
landed with `shouldBindFolder`. Their files are ordered by `localURI`
(`localizedStandardCompare`, July's order: the server lists zip storage
order, which DAISY doesn't make the reading order), flattened by
`volumeChildFileNames` and numbered ("001 - Disc 1 - 01.mp3"), because the
import orders a folder by name. No playlist file: 6.0's import makes every
file in a folder a part, so July's `playlist.m3u` became a junk part. The
real reading order (NCC / OPF spine) is a server follow-up. The banner
announces each status change to VoiceOver.

**Loans.** `HummingbirdLoanExpiryScanner` (launch and every foreground,
owned by `MainCoordinator`) takes Hummingbird entries whose due date has
passed: returns each to its own connection (failure logged, the delete
still happens), then deletes it like a user's delete (stops the player if
it's the loaded book, `.deep`, rebuilds the parent, schedules the sync
delete) and posts `.libraryItemsRemoved`, which `MainView` answers with a
list reload. A failed delete keeps the entry for the next scan. The entry is
checked again before the return and after it, and only the same entry at the
same path is deleted: a book moved (or another put in its place) while the
return was out is left for the next scan to find where it is now. An expired
copy of a book that another copy still has on loan (borrowed again) is
deleted without a return, since a return ends the book's loan on the server.
NNELS has no due dates, so it does nothing there. A user's delete returns the book
through `MediaServerDeletion` (see the provenance store section) and
`HummingbirdLoanReturns`.

**Bound-book completion.** `MediaServerBoundBookCompleter` binds the
folder into one book once it's in the library (opt-in through
`shouldBindFolder`; Hummingbird, share links and SoundBooth set it).

### SoundBooth (`Shared/SoundBooth/`, `BookPlayer/SoundBooth/`)

Downloads what a SoundBooth Theater (soundbooth.app) account owns: audio
dramas and audiobooks sold as titles and as season bundles. 6.0 base since
slice 3. The API (`api.soundbooththeater.com`) is the private one its web
player speaks, worked out from that player; `SoundBoothAPIClient`'s header
comment lists what it insists on. The client key in
`SoundBoothAPIClient.Configuration.production` is SoundBooth's own public
key from its web player: it names the client, grants nothing without an
account's session, and isn't a secret of ours, so it's in the code rather
than an xcconfig.

**Where it lives.** Models, the API client, the transport, the connection
data and `SoundBoothConnectionService` are in `Shared/SoundBooth/` (6.0's
connection store is internal to BookPlayerKit); the screens and the library
view model are in `BookPlayer/SoundBooth/`.

**Connections.** `IntegrationConnectionStore<SoundBoothConnectionData>`
under the July keys `soundbooth_connection` and
`soundbooth_active_connection_id`. The stored shape is July's five keys (id,
email, userId, jwt, sessionCookie); the store's `url` (the one API address),
`userID` (the account's id) and `token` (the JWT) are computed. A record
with an empty id or JWT is dropped at load, and a sign-in answer without
either is refused. Signing in to the same account again keeps its
connection id, which downloaded books' provenance names; a renewal that
lands on another account adds that one instead.

**Sign-in.** Passwordless: the account's email, then the code SoundBooth
emails to it, verified for a 30-day JWT and the `iglu.sid` cookie the same
answer sets (the data calls want both). Its own small sheet
(`SoundBoothConnectionView`), since the shared flow is built around a
server address and a password. Closing the sheet cancels the request in
flight and the service checks for that before saving. Spaces in a pasted
code are dropped. Once signed in, a 401/403, or the API's code 50230 (sent
with a 200), is `sessionExpired`: the library offers Sign In with the email
filled in. The sign-in calls themselves never say a session expired (there's
none yet): a 401/403 there is a plain refusal. The API's refusals show its
own words ("That code has expired") through `IntegrationError.serverMessage`.

**Transport.** `SoundBoothHTTPClient` keeps no cookies at all: 6.0's shared
client keeps a jar (Audiobookshelf's OIDC needs it), and a stale `iglu.sid`
riding along makes SoundBooth refuse a new sign-in. The session cookie is
sent by hand.

**Library** (`SoundBoothLibraryViewModel`, rules from July, worked out on a
bundle-heavy account and an à-la-carte one). The owned set
(`library-elements/list`) is required; `series/list` and `groups/list`
name and order series and seasons and are best-effort; the catalog
(`items/list`) is asked only when an owned title's series has no name,
since its populated references name the series and seasons the lists leave
out. Top level: series, then season bundles of a series nobody names, then
titles of no series under "Other Titles". A series: its seasons in order
(bundles and seasons owned episode by episode), then titles outside a
season, split into sections by format (audiobook, cinematic, immersion,
bonus, then others by name, then what has none) when it's owned in more
than one. A bundle lists no episodes of its own: they're fetched when the
season opens (`items/list` with its `groupId`) and kept until a refresh.
Episodes not out yet show "Releases <date>" and don't download; release
times parse with and without fractional seconds.

**Downloads.** A title is a folder named "Series - Title" (through
`MediaServerDownloadFolders`, "… 2" on a clash), its chapters
"001 - <chapter>.mp3" numbered by position (SoundBooth's own `number` can
repeat), recorded as landed with `shouldBindFolder` so the completer binds
it into one book. A season downloads its released episodes as one book,
"E001 001 - ….mp3", episodes numbered among those that have chapters.
"Trim Repeated Credits" (on unless turned off, kept in the shared defaults)
keeps only the season's first opening credits and last closing credits; a
credits chapter in an episode's first half counts as opening. A chapter's
audio is where `resources/play` redirects: the redirect is read, not
followed, and never replaced by a URL built here (July saved CacheFly's
HTML 404 page as chapters). Every chapter resolves before anything is
queued, at 192k; the CDN requests carry no credentials. The book starts at
the account's newest saved position the plan can place, plus the length of
the kept chapters before it (`seedTime`, applied once when bound); nothing
under a second, a missing length, or a failure to read the positions means
no seed. Positions are only read: SoundBooth's apps write theirs through
PowerSync. A download, and a season's episode list, goes out with the
account the library on screen was listed for (`listedConnectionId`),
whichever is active at the tap: logging out of the active account makes
another one active, and the screen then reloads that one's library from the
top. Only the latest library load's answer is kept, and a season's episodes
only for the listing they were asked under, so a slow answer for the
previous account can't land after the new one's. An account signed out
meanwhile asks nothing, and is checked once more just before anything is
queued.

## ABS public share links (universal links)

Share a book with people who have no account on the server (6.0 base).

Sharer side: "Share Link" in the item options (`shareLinkOption` in
`ItemListView`, 6.0's `for items:` + select-before-acting style) opens
`ShareLinkSheetView`. Which server book it is comes from
`ShareLinkSource.resolve`, in this order: the item's own Audiobookshelf
stream link (an upstream `ExternalResource`, its saved connection found by
`hostId` through `IntegrationHostResolver`), the provenance recorded for
its downloaded file, the provenance a folder's files agree on
(`unanimousDescendantSource`, for a volume assembled from one multi-file
download), and with none of those plus an active ABS connection, a title
search on that server (exact match preferred; the sheet shows
"Title – Author" and records the match as provenance on the first
successful mint). Recorded provenance counts only when its server is saved
here: a download from a server that's since been removed is searched for
by title like a book with no provenance. An item that streams from or was
downloaded from another kind of server, streams from an ABS server not
saved here, or came in through someone else's share link (the
`public-share-link` sentinel) gets no row.

The server calls are in the Shared ABS service
(`AudiobookShelfConnectionService`, "Public share links (fork)"): the
media-item id lookup, `POST /api/share/mediaitem` (downloadable, expiry in
epoch ms or null), revoke, and the share page URL
`https://<server>/share/<slug>` (router base path kept). They use the
service's injectable `httpClient` and go to the item's *originating*
connection, and fail without a request when that connection is gone: no
other server is ever sent its item id. The active connection is used only
when no connection is named. Status mapping: 409 already
shared, 403 not permitted (sharing is admin-only; never "session
expired"), 401 session expired. Minted links are cached in standard
defaults (`MintedShareLinkCache`, `userSettingsMintedShareLinks`) for reuse
and revoke.

Recipient side: the URL is a universal link
(`applinks:audiobooks.thealvernaz.space` in both entitlements files; the
fork signs with `BookPlayer-NoCarPlay.entitlements`, picked by
`BP_ENTITLEMENTS` in the Mac's off-repo xcconfig; AASA served by an nginx
sidecar in the `audiobookshelf` stack on dockge, appID
`BJG744KCUJ.ca.cobd.bookplayer`, paths `/share/*` and
`/audiobookshelf/share/*`). `CommandParser.parse(activity)` turns a
`NSUserActivityTypeBrowsingWeb` activity for `…/share/<slug>` into
`Command.sharedImport`; the `bookplayer://` URL scheme refuses that
command, so a web page can't start a download from any server.
`SceneDelegate` passes a cold-launch web activity on, and
`ActionParserService` queues it like any action until the services
exist. `SharedLinkImportService` GETs `/public/share/<slug>` (keeping the
`share_session_id` cookie ABS sets; track URLs 404 without it), downloads
the tracks into one folder with zero-padded names (`001 - <title>.<ext>`,
an extension only when it's really an audio type, else from the MIME
type) through `SingleFileDownloadService`'s `fileNames` overload, and only
from the share's own scheme, host and port, since each request carries the
cookie. Folder and track names go through upstream's
`MediaServerFileNames.sanitize` and a 200-byte cap. Each share takes a
folder nobody else holds (`reserveFolder`: not in Documents, not filled by
a queued download, not recorded by another import), so two shares with the
same title become `Dune` and `Dune 2`; no random suffix, because the
folder's name becomes the book's title. The folder's
provenance is registered as landed, bind-on-complete, with the sentinel
`connectionId = "public-share-link"` (no server to report progress to), so
`MediaServerBoundBookCompleter` (`BookPlayer/Services/`) binds it once
it's imported. A sharer tapping their own link gets their copy opened
instead (dedupe by ABS library item id in the store). Without the app, the
link lands on ABS's own share page, which plays in the browser.

## Media-server provenance store

`MediaServerSourceStore` (`Shared/Services/MediaServer/`, both frameworks)
remembers which library items were downloaded from a media server and from
which server item. Streamed items don't need it: 6.0 links them with
`ExternalResource`. An entry moves through three stages:

1. pending, by request URL: registered when the ABS or Jellyfin service
   builds a download request (`createItemDownloadRequest`), or for a
   one-file Hummingbird book;
2. landed, by path under Documents: `MediaServerSourceTracker` moves it
   there when `SingleFileDownloadService.savedFilesPublisher` reports the
   file saved, with its real destination (never on `.finished`, which is
   sent before the move and for failed downloads too; an error drops only
   the pending entry). A multi-file download into a named folder
   registers the folder as landed up front through
   `MediaServerDownloadFolders.reserveFolder` (share links, Hummingbird).
   When the last download into that folder ends
   (`SingleFileDownloadService.folderDownloadsEndedPublisher`, sent from the
   completion step after that download's own move), the tracker lets go of
   the folder's landed entries if the folder is missing or empty (hidden
   files aside); one that can't be listed keeps them, and the folder itself
   is never deleted (the import may already hold it). `ImportOperation`
   records provenance before it removes a source from Documents, so a
   missing folder never still holds entries the import was about to take;
3. resolved, by library `relativePath`: `ImportOperation` brings landed
   entries (a folder's with its contents) to the name the import really
   gave the item (`x-1.m4b` on a clash); a downloaded zip's entry goes to
   each extracted audio file or wrapping folder (sidecars skipped); a
   refilled missing book gets the entry at its own path. A file discarded
   on the import screen drops its landed entry (`ImportManager.removeFile`).

Resolved entries follow the library in `LibraryService`, where 6.0 also
keeps its other path-keyed stores: per item inside `moveItems` (from the
item's old path, prefix-aware, only for items that really moved), once in
`renameFolder`, per item inside `delete` (local and sync deletes both pass
there). It is not transactional with Core Data: it changes as each file
operation succeeds, so a failed library save afterwards (a `fatalError`
anyway) could leave them out of step.

A user's delete (`ItemListViewModel.handleDelete`, two calls around
upstream's delete) reads `MediaServerDeletion.snapshot` first: the entries
at and under each deleted item, minus a folder's own entry on "folder
only". Afterwards, thrown or not, the server items no resolved entry still
names (kind, connection, item id) are posted once each as
`.mediaServerItemsDeleted`. Identity, not path: a "folder only" delete's
moved books, the rest of a batch that failed partway and another copy of
the same book all keep their entries, so none of them is reported. Sync and
the loan scanner delete without it.

`AppServices` owns the one instance and gives it to `LibraryService` at
setup (background launches too); `MainCoordinator` wires it into
`ImportManager`, the ABS and Jellyfin services, the tracker, the
completer and the environment. Reads are cached in memory until the next
write, with a per-folder summary for `unanimousDescendantSource`, because
the library's item menus ask about every row on screen. So the app has one
store, `MediaServerSourceStore.shared`: `AppServices` holds it and the
environment key defaults to it (not a placeholder, unlike the other
`@Entry` defaults), and the initializer takes its defaults explicitly so a
second app instance can't appear by accident. Tests make their own on a
suite. Keys and shapes `MediaServerSourceStore.resolved`
and `.pending` are the July ones (JSON data in standard defaults), so July
installs keep their entries; the landed stage is a new key.

Audiobookshelf and Jellyfin entries also carry the server's `hostId` (the
connection's `stableHostId`, recorded when the download starts and kept
current by `MainCoordinator`), which is what progress sync needs; see the
next section. The July Tortuga-sync gating that read the store isn't on the
6.0 base: the fork's builds point `BP_API_DOMAIN` at a placeholder, so no
BookPlayer account can sign in and nothing reaches BookPlayer's server.

## Progress sync (6.0 base, slice 4)

Upstream 6.0 already pushes the position of LINKED books (stream imports,
streamed-then-downloaded books, sync-adopted links) to their Audiobookshelf
or Jellyfin server, on every tier with no BookPlayer account:
`LibraryService.updatePlaybackTime` puts providerName/providerId/hostId on
the progress update, `SyncQueueService` queues an `externalUpdate` task in
that provider's lane (10 s throttle, coalescing, retries), and
`ExternalUpdateProgressOperation` finds the connection by `hostId`
(Jellyfin: UserData write; Audiobookshelf: PATCH `api/me/progress`). An
unresolved host is consumed, never retried, so a removed server's updates
are dropped for good, not kept for later.

Downloads ride the same path, one writer by construction: in
`updatePlaybackTime` the link's keys win, and only a book with no streaming
link gets keys from its provenance (`MediaServerSourceStore.pushKeys`). So
a download that refilled a linked book, or adopted a link through sync,
still has exactly one writer. `pushKeys` answers only for an Audiobookshelf
or Jellyfin entry with a `hostId`, and not for the tracks of one multi-file
item (another entry for the same server item in the same folder: a zip
without a wrapping folder lands its tracks as separate books); copies in
different folders each push, as upstream's streamed copies do. It checks
kind and host first and caches its answer per path until the next store
write, because playback asks on every tick. Coalescing in
`SyncQueueRepository` matches (providerName, hostId, providerId), so the
same item id on two servers stays two tasks (upstream matched by id alone).
Hosts stay current: `MainCoordinator.refreshProvenanceHosts` sets each
entry's `hostId` from its connection at launch and whenever the
Audiobookshelf or Jellyfin connections change (observation reports a change
before it lands, so the refresh runs on the next main-actor turn); an entry
whose connection is gone keeps its last host, so adding the same server
again resumes its pushes.

Changes from July for Audiobookshelf/Jellyfin downloads: they push on every
tier (July: TestFlight or Pro), Jellyfin gets UserData writes instead of a
playback session (no "now playing" in its dashboard), and the end of a book
isn't flagged finished on the server (upstream doesn't for streamed books
either; the last position, about 100 %, still goes).

Hummingbird isn't an upstream provider, so it keeps a fork path, July's on
the 6.0 base. `HummingbirdProgressReporter` (in `HummingbirdBackgroundWork`, which
`MainCoordinator` keeps with the loan returns, expiry scan and bookmark pull)
posts a bookmark `{currentTime, duration, progress, isFinished}` to
`POST /protocols/hummingbird/v1/bookshelf/bookmark/{node_id}` on the
connection the book's provenance names (`reportBookmark`, failing closed
for a removed connection): a `.bookPlaying` tick at most every 15 s per
book, the position on `.bookPaused`, and on `.bookEnd` the book it last
reported, finished or not as the player now says. `.bookEnd` names no book
and 6.0 posts it twice, the second after the next book loaded, so the
reporter never reads `currentItem` then: it forgets the book once its end
is reported and whenever another book is loaded. One bookmark per book is
on its way at a time, the newest waiting. No gate, failures logged.
`HummingbirdBookmarkPuller` (launch, foreground, `.importItemsInserted`)
asks the server (`fetchBookmark`, GET) of each Hummingbird book still at 0,
unfinished and not loaded in the player, once per launch, and applies a
position above 0 (held to the book's length) only if, when the answer
arrives, the same book (uuid) is still at that path with the same
provenance, still unplayed and still not the player's. The player check is
what protects a book the user just started: playback saves its position a
couple of seconds late (`scheduleSaveContext`), and the library's reads
(`getSimpleItem`, a dictionary fetch) see only saved values. Upstream
decided media servers' positions are never pulled; that's about
Audiobookshelf and Jellyfin. The Hummingbird puller (DAISY bookmarks) and
SoundBooth's one-time download seed are fork features outside it.

SoundBooth sends nothing: its apps write positions through PowerSync.

## Library export

The item options' Export (`shareOption`, `SimpleLibraryItem`'s
`Transferable` in `SimpleLibraryItem+SwiftUI.swift`): a book goes as its
real audio file (`.audio`, the original file, no staging copy), a folder or
bound book as a zip named after its title (`ShareExportArchiver`,
`NSFileCoordinator`'s `.forUploading`), both with a suggested file name
(the Mac's Save to Files needs one). Export is dimmed unless the file is
on this device (a book's file exists; a folder's books are all
downloaded), and the share sheet's preview shows the title. The dead
UIKit `BookActivityItemProvider` is gone.

## Share-extension web-URL imports (6.0 base, slice 5)

The share extension takes web links as well as files: an http(s) link
to a file BookPlayer imports (`ShareDownloads.supportedFileExtensions`:
the audio formats, mp4/m4v/mov and zip). The activation rule
(`BookPlayerShareExtension/Info.plist`) keeps upstream's four file types
and adds `public.url` without `public.file-url`, so a PDF from Files
still doesn't offer BookPlayer (July's rule did). Any other link the
share sheet hands over is dropped, so an unsupported page shows an empty
list.

Done copies files as upstream does (a failed copy is now recorded) and
starts one background session for the share's links, with an identifier
of its own (`<bundle>.shareext.<uuid>`): a background session may only
be used by one process at a time, and an extension process can take a
second share before it's gone. Both processes build the session from
`ShareDownloads.sessionConfiguration` (shared container = the App
Group, launch events on, serial delegate queue) and hand it the same
delegate, `ShareDownloadReceiver`:

- a finished download is judged and moved into the shared folder
  (`ShareDownloads.finish`): an error status, then July's layered type
  rules (web and error types never; audio, video and archives always;
  the name's extension decides the rest). The name is the server's
  suggestion or the link's, through upstream's
  `MediaServerFileNames.sanitize`, an extension put back when sanitizing
  took it, cut to 200 bytes, numbered on a clash ("Dune 2.m4b"; July
  put a uuid in front of every name, so in the book's title). Upstream's
  shared-folder watcher imports it;
- every task error is a failure, cancellation included (nothing in
  BookPlayer cancels a share's download); a cancellation the system made
  because the app was force-quit says so;
- each task's end is marked done in `ShareDownloadSessionRegistry`
  after its file or failure is written (same serial queue).

Reconnecting: iOS wakes the app for a share's session once the
extension is gone (`BackgroundSessionWakeCoordinator` owns the
`shareext.` prefix: it recreates the session through
`ShareDownloadSessions.activate` and answers when its events finish,
with nothing to settle). iOS never relaunches an app the user
force-quit, so the app also reconnects, at launch and on every
foreground, to registry sessions older than 2 minutes. The margin is
there because the extension may still hold the session just after a
share; it's a margin, not proof. A session is closed
(`finishTasksAndInvalidate`) only once its events are known delivered:
the system's "finished events", or every task the share started marked
done. It's forgotten in `didBecomeInvalidWithError`, after its last
delegate call; the extension forgets the sessions it saw through itself
the same way. A record older than a week is dropped.

Failures (`ShareImportFailure`, with a `Reason`, not text: the extension
bundles no strings, so July's extension-written messages were the raw
keys) wait in the App Group until shown. `LibraryRootView` reads them on
first load and every activation into an alert plus a VoiceOver
announcement, and removes exactly the ones shown when OK is pressed.
The alert's value is cleared and set again on every activation, since
SwiftUI keeps the value of an alert it dropped under a cover and would
never show it.

Cross-process state between the share extension and the app lives in
files in the App Group container, one file per record
(`share-import-failures/<id>.json`, `share-download-sessions/<id>.json`
plus `<id>.done/<task>`), so neither process ever reads, changes and
writes back what the other is writing. July's single-file
`share-import-failures.json` and `share-canceled.json` are deleted at
launch; its `ShareCancelStore` is gone (nothing could ever write it:
Done blocks the extension's window before Cancel could follow it).

## Player clock: the seek in flight and the paused position (6.0 base, slice 6)

Upstream 6.0's `PlayerManager` judges every player reading against the
last position it trusts (`PlayerTimeSample`, from upstream's CarPlay fix
#1605) and seeks back when the player jumps to a file's start on its own.
The fork moved that state out of `PlayerManager` into `PlayerClock`
(`BookPlayer/Player/PlayerClock.swift`, a value type with tests) and added
one state, a seek of ours in flight:

- A user seek (`jumpTo`, the resume seek in `initializeChapterTime`, smart
  rewind) goes through `seekPlayer(to:)`: readings are held back until the
  seek lands (a reading within 1.5 s of the target, or the seek's own
  completion), so a tick that still reads the old position can't become
  the baseline. Without it, restarting a chapter from more than 30 s in
  could be undone (upstream #1641/#1664: the landed 0.1 judged against the
  stale old position read as a snap to the start). Not reproduced on a
  simulator; the code allowed it.
- Bounded: a seek whose completion doesn't come stops holding readings
  back after 3 s, and they're judged against its target as before, so the
  original race can come back after that. A pause inside that window
  takes no snapshot (the seek's own landed save covers it).
- Where a seek lands is saved (book time for bound books). Completions are
  matched by a per-seek id, so a late one can't settle a newer seek, even
  to the same time.
- On pause, before `.bookPaused` is posted, the player's own reading is
  saved when it's on the current chapter's file (and attached to the
  player), nothing of ours is in flight, and the clock takes the reading,
  so listeners (the Hummingbird reporter) don't get the last 1 Hz tick.

Not re-ported from July: the FLAC fast start (loading flac/ogg/opus/wav
without precise timing, the #1504 fix) and the seek-tolerance stack built
to repair what it caused (zero then bounded tolerances, the autoplay gate).
6.0 loads local and cloud files with precise timing and seeks with default
tolerance, so long FLAC books start slowly again, as in upstream.

Upstream fixed #1641 its own way in #1686 (2026-11-07): `ClockState.seeking`
replaces `.recovering`, holds readings until the latest seek's completion,
and has no time bound, so an unfinished completion ends the wait. Cherry-
picked on 2026-11-08 keeping `PlayerClock`, the fork took the rest of it:

- The restore before resuming (`restorePlayerTimeIfNeeded`, the iOS 27
  paused snap-back) is a seek of ours through `seekPlayer(to:)`, so readings
  of the file start before it lands no longer trigger a second seek back.
- A completion that settles the clock runs `updateTime()`, which judges and
  publishes where it landed (position, chapter, Now Playing, `.bookPlaying`).
  Paused, the player's one tick for a seek can come before it lands and be
  held back, and no other follows. A landing the clock refuses (the file
  start, from a seek well into it) is put back at once.
- Upstream's `PlayerManagerTests` seek harness (`SeekControlledPlayer`,
  `ReadyPlayerItem`), with seams `audioPlayer`, `playerItem`,
  `playerItemRelativePath` and `clockNow` internal for tests. The fake
  reports the installed item as its `currentItem`, since the fork settles a
  seek only on the current chapter's file.

Kept from the fork: the 1.5 s landed shortcut, the 3 s bound, per-seek ids,
the current-file check, and an unfinished seek holding readings until the
bound (upstream's reason to end the wait there, a clock stuck for good, is
what the bound already prevents). Upstream's test that an interrupted seek
resumes tracking is adapted to that. When upstream `develop` is next merged,
resolve `PlayerManager`'s clock hunks to the fork's side.

## Select-all and whole-level actions load the whole level (6.0 base, slice 7)

A Jellyfin folder or search, and Audiobookshelf's Books tab, load 20 items
at a time as you scroll. Upstream's select-all, whole-level Stream and (on
Audiobookshelf) whole-level Download acted on the items loaded so far
(upstream #1661). Now each loads the rest first (`loadRemainingItems()` on
both view models), then acts:

- Jellyfin asks once, from where the pages stopped, with no limit (checked
  on a live server: a folder of 1661 asked from item 20 returned 1641).
  Audiobookshelf asks for the whole tab (`limit: 0`, as its Folders tab and
  filtered levels do) in the tab's sort and replaces the pages. Either way
  the total becomes the count received, so paging stops (Jellyfin's
  `updatedTotal` would publish a placeholder a page past the end; the
  Audiobookshelf server counts rows the app can't read).
- The load takes the fetch slot, stopping a page in flight, and is stopped
  like a page: the screen closing, a search or sort change, leaving
  selection, and a second tap on select-all, which reads "Cancel" while it
  runs. Every fetch in the slot (pages, Jellyfin's top level, Audiobookshelf's
  search) stays silent once superseded and clears the handle only if it wasn't
  cancelled (whoever cancels clears it), so a late answer can't change the
  list or let a page start alongside the load.
  A cancelled request (`URLError.cancelled` from URLSession and Get) is no
  error.
- The loading overlay says "Loading every item…" and VoiceOver hears it;
  when select-all's load lands, the selection count is announced, since
  VoiceOver doesn't read the title changing.
- Audiobookshelf's whole-level Download loads before its dialog, so the
  count is right (Jellyfin's already resolved its requests first).
- A selection resolves in the order shown (`items.filter`), not the
  selection set's.

Seams for tests: `loadPage` (Jellyfin), `loadBooksPage` and
`loadSearchResults` (Audiobookshelf), defaulting to the services, and the
Audiobookshelf screen's `searchDebounce` (350 ms; tests set a long one so a
query they set never refetches on its own).

## Title and author tags (6.0 base, slice 7)

`AudioMetadataService` compared each tag's common key with format-specific
keys (aART, the 3GP author, ID3's original artist…), which have none, so
those fallbacks never matched: an m4b whose only author tag is its album
artist imported as "Unknown author" (upstream #1665). The common keys come
first as before (author, artist; title, album name), then the
format-specific tags by identifier (`AVMetadataItem.metadataItems(from:
filteredByIdentifier:)`): author from the 3GP author, ©ART, aART, ID3's
original artist and TPE2 (the ID3 album artist); title from TALB, ©alb and
TOAL. A file that read an author or title before reads the same one.

## DAISY books (December 2026)

DAISY 2.02 and DAISY 3 audio books (what CELA, NNELS and other libraries for
print-disabled readers lend) import as bound books and play with heading and
page navigation. Plan and decisions: `~/scratch/bookplayer-daisy/PLAN.md` on
the homelab. Books from a DAISY Online library come in the same way, see the
next section.

- Parsing (`BookPlayer/DAISY/`, app target only): `DAISYPackageLocator` finds
  books in an unpacked folder (`ncc.html`, or an OPF with an NCX), and
  `DAISYBookParser` turns one into `DAISYNavigation` (`Shared/DAISY/`): the
  audio files in reading order, headings (levels 1 to 6), pages, skippable
  passages and anything that stops the files playing straight through as the
  book's own timeline says. The markup parser is forgiving on purpose: real
  `ncc.html` files are malformed HTML. Text-only and protected (PDTB2) books
  are refused with a message, never imported as loose files.
- Landing (`DAISYPackageImporter`): a book is laid out in staging inside the
  unpacked folder (audio renamed `001 - <name>` in reading order, the book's
  own files under `.daisy/book/`, `.daisy/navigation.json`, and a landing
  journal `.daisy/landing.json`), then moved into Processed in one move. The
  library's insert (`LibraryService+DAISY.applyDAISYLanding`) binds it,
  titles each file by the heading it starts with ("Part 2, continued" for one
  that starts mid-section, the book's title for one before the first heading,
  unless the file's own tags gave it a title), credits each file whose tags
  name no artist to the book's authors (`dc:creator`, or the NCX
  `docAuthor`; the player shows the first file's author for the whole book,
  so without this a CELA book said "Unknown author") and ranks the files in
  reading order; the journal is marked complete after the save.
- The source: the journal names the app's own source zip or folder (and the
  book's folder inside it) before the move. The import removes the source
  once every book in it is in and nothing else of it is still to come:
  straight away when it held only books, at `ImportOperation.finish` when
  other files in it were still being imported; it sets `releasesSource` in
  the journals first. A refused or unreadable source is kept and said
  (`ImportOperation.failureMessages`, shown by `LibraryRootView`). Importing
  a kept source again skips the books it already landed (same source, same
  folder in it, same identifier, not yet released), so a retry or a re-import
  after a kill never brings a book in twice.
- If the app dies between the move and the save, `DAISYLandingCompleter`
  finishes the landing at the next launch, removing the source only if the
  journal says the import was done with it and the file at that path is still
  the one the book came from (`SourceFingerprint`: file number, size, date;
  another file saved under the same name since is left alone). It runs once per launch and only
  touches journals another launch wrote (`DAISYLandingJournal.currentSession`):
  a landing of this launch belongs to its import, and finishing it here would
  put the book in the library twice.
- A bound DAISY book's order is never changed: `sortContents` and
  `freezeVisibleOrder` refuse it (`isBoundDAISYBook`), and binding a folder
  with DAISY navigation puts its files back in reading order. Every saved
  time in the book depends on that order.
- Playback (`DAISYPlaybackController`, owned by `AppServices`): follows the
  player, reads the navigation of a bound book that has one, and places it on
  the loaded timeline (`DAISYPlaybackNavigation`, positions are per file and
  only become book times here). A mark at a later file's very start is placed
  `fileStartMargin` (1 ms) inside it: `PlaybackService` cuts each chapter's
  start to 5 decimals but not the previous chapter's end, so the exact start
  can fall in the previous file, and a jump there loaded that file at its end
  and left the player screen on the wrong chapter. The player shows previous/next by the chosen
  unit, "Navigate by" (adjustable: any heading, each level, pages, bookmarks;
  remembered per book in `UserDefaults.standard`) and the position line,
  which carries UIKit custom rotors (`DAISYPositionView`): a rotor there has
  to move playback, which SwiftUI rotors can't. The list button opens
  Contents (headings with VoiceOver heading levels, pages, chapters); Go to
  page is in Contents and the More menu. The remote's next/previous track
  move by the unit in a DAISY book and skip as before in any other. The
  player's change of book reaches the controller a moment late, so every
  move and position check first asks the player which book it has now
  (`currentItemPath`) and does nothing with marks of a book it has left.
- Books that don't play straight through (gaps, a clip played twice or out
  of order) still play file by file; the navigation marks them reduced
  compatibility and Contents and the book's details say so.
- Not yet: the watch (plays by chapters), the iPhone Duo list panel (shows
  chapters, not Contents), skipping skippable passages, Hummingbird downloads
  keeping navigation.

## DAISY Online libraries: CELA (December 2026)

A DAISY Online (DODP 1.0) client, so a reader borrows and downloads books
from CELA's Direct to Player service, or any other library that speaks the
protocol, inside the app. A downloaded book is a plain local DAISY book (the
section above); nothing ties it back to the library afterwards.

- Protocol (`BookPlayer/DODP/`, app target): `DODPClient` is an actor, one per
  account. A session (logOn, getServiceAttributes, setReadingSystemAttributes)
  starts on the first call and again, once, when the service says it's gone;
  a service error is asked again once after `serverErrorRetryDelay`. Requests
  are SOAP over an ephemeral, cookieless session (`DODPSessionTransport`);
  `DODPCookieJar` keeps the session cookie and gives it only to the service's
  exact origin. Answers are read forgivingly by local name
  (`DODPXMLReader`, `DODPResponseReader`). CELA's real answers of 2026-12-19
  are fixtures (`DODPCELAFixtures`) with tests of their own.
- Accounts (`Shared/DAISYOnline/`): `DAISYOnlineConnectionData` in the
  Keychain (`.daisyOnlineConnection`) through `IntegrationConnectionStore`,
  wrapped by `DAISYOnlineAccounts`. The password is kept: a library ends
  sessions when it likes and the next logOn needs it.
- `DAISYOnlineService` (app target, built by `MainCoordinator`, environment
  `daisyOnlineService`) saves an account only once its library took the name
  and password, keeps one client per account, and retires the old client when
  an account signs in again or is removed (`DODPClient.retire`: the session
  ends, no call starts another or uses the session it keeps while its logOff
  is out, and an answer that lands after it is dropped with its cookie,
  so a download still holding it stops quietly instead of signing in with the
  old password). The library screen is keyed by its client
  (`DODPClient.instanceID`), not the account: signing in again keeps the
  account's id, and the bookshelf must not keep the retired client. Libraries offered by name are
  `DAISYOnlineLibrary.known` (CELA); any other is an https address.
- Screens (`BookPlayer/DAISYOnline/`): the fifth service in Media Servers' Add Server menu
  ("DAISY Online", `IntegrationKind.daisyOnline`). The bookshelf is the
  "issued" list then the "new" one (books lent but not issued yet; CELA puts a
  book borrowed from a search there while it gets it ready). Find Books
  follows the library's own questions (`DAISYOnlineQuestionsViewModel`: a
  lone one-choice menu answers on the pick). A search result offers Borrow
  (issueContent); CELA answers a borrow with a fault whose words say the book
  is being processed, so a library's fault words are shown as its answer
  (`DAISYOnlineErrorMessage`), never as a crash or a bare error. Only a book
  on the bookshelf downloads. A downloaded book stays on the bookshelf, as in
  EasyReader, until it's returned (CELA's EasyReader guide: deleting a book
  there is "Return book", and a return clears it on every device). Search and
  browse leave out CELA's text-only versions: CELA lists each book's text
  version beside its audio one, and only the id says which is which
  (`CELASearchRef`: `<number>-searchRef-D3_TXT_D2P` is text, `..._AUD_...`
  audio; an id of any other form is kept). The bookshelf is never filtered.
  A row names who reads the book ("Read by ...", the metadata's narrators as
  the library gives them, a synthetic voice's name such as "Kendra" included:
  Matt chose that over guessing human or synthetic, 2026-12-20). CELA has no
  question that filters by narration, and its website's "human-narrated"
  preference doesn't reach DODP (tried and turned back off, 2026-12-20).
- Returns (`DAISYOnlineLoans`, environment `daisyOnlineLoans`, nil where
  nothing can return books, so no Return shows): a book screen's Return
  (issued books only, not "new" ones, not one whose metadata says
  `requiresReturn` false) asks first, naming the library and saying the
  library copy goes too when there is one. DODP wants a book's files gone
  before it's returned (5.2.3), so Return stops a download, asks the library
  whether the book is issued and returnable (`DAISYOnlineLoanStatus`), and only
  then deletes its copies here (through `LibraryItemRemover`, the same steps
  as the library's Delete, posting nothing) and sends returnContent. A book
  that isn't issued anymore has its copies deleted and nothing sent; one the
  library keeps is refused before anything is deleted; a copy that can't be
  deleted, or a download's waiting files in Caches that can't be removed
  (`DAISYOnlineDownloads.discard` throws), stops the return. A bookshelf the
  library handed over only in part (paging stopped short of its total) proves
  nothing about a book missing from it: nothing is deleted
  (`DAISYOnlineLoanStatus.IncompleteBookshelf`). Deleting a book's last copy in the library
  returns it (`.mediaServerItemsDeleted`), after waiting for a download of it
  the reader started again: if that lands a copy, the loan is kept. A delete
  whose return fails says so in an alert, naming the book and saying it's
  still on the bookshelf. One return per book at a time:
  `DAISYOnlineDownloads.holdForReturn` is taken before the first await, and
  a held book doesn't start downloading; Return is refused while the import
  has the book (`.adding`), since it would land after the return.
  Copies are found by a mark, never by a remembered path: the import writes
  `.daisy/loan.json` (`DAISYOnlineLoanMark`, account id and content id) into
  each book before it moves into the library, and `DAISYOnlineLibraryCopies`
  walks the library folder for marked book folders (`.daisy` folders skipped;
  the reader can name a folder ".Reading"),
  off the main actor; each folder's mark is read again just before it's
  deleted, since the library can change while the walk runs. A marked folder
  the library doesn't list is removed as a folder. Return passes whether its
  question said a library copy goes too: a copy found when it didn't (a
  download landed while the question was up) refuses (`copyInLibrary`) and the
  reader is asked again, now told. A loan's import records every book that landed even when another
  book of it failed, and brings in nothing beside its books (no mark would tie
  a loose file to the loan). Books downloaded with the first CELA build
  (20261220051919) carry no mark: Return leaves their library copy, which the
  reader deletes by hand (decided: matching by title could delete the wrong
  book). A download
  whose files hold no DAISY book is refused before the import, which would
  bring it in as loose audio nothing ties to the loan.
  A book given back here stays off the bookshelf while the library goes on
  listing it (`DAISYOnlineReturnedBooks`, per account, in memory for the
  run): a library can answer from a list it read before the return. It's
  forgotten once a list leaves it out, or when it's borrowed again, and each
  bookshelf that still lists one logs a count, never an id. After a return
  the book screen offers neither Download nor Return (`isGoingBack`), and a
  "new" list cancelled by leaving the screen isn't logged as a failure.
- Provenance kind `daisyOnline`: builds from before December 2026 decode the
  whole provenance map at once and lose every entry over one kind they can't
  read, so `MediaServerSourcePersistence` stores kinds older builds read under
  the old key and newer ones (`MediaServerKind.isReadableByOlderBuilds` false)
  under `<key>.newerKinds`, and reads each entry on its own, so one it can't
  read costs only itself. A new kind must be added there as not readable by
  older builds.
- Downloads (`DAISYOnlineDownloads`, environment `daisyOnlineDownloads`,
  lives as long as the app): every book is issued before its files are asked
  for, on the bookshelf already or not; a service must answer true for a book
  it has issued (DODP 1.0, 5.1.4). CELA drops a lent book's files some hours
  after the borrow (getContentResources answers invalidOperation, "Resource
  for '<id>' is not found", the book still on the bookshelf) and builds them
  again after an issue, in the background: the issue says true and the files
  come some minutes later, and an issue asked while it builds may take 31 s to
  say false (all seen 2026-12-20, with the probe as well as the app). So
  `DAISYOnlineBookDownload.readyFiles` treats a bookshelf book it won't issue,
  and files it says aren't there, as not ready yet: the phase becomes
  `.waitingForLibrary` ("The library is getting this book ready", Cancel
  offered) and it asks again every `notReadyPause` (30 s) up to
  `notReadyAsks` (10) times, issuing again only while the issue was refused
  (the files came 72 s after one issue with nothing asked between), then
  tells the reader to try again later
  (`daisy_online_error_not_ready`). A "new" book that's refused wasn't lent,
  and says so at once. Then `DAISYOnlineDownloadPlan` refuses a protected book, a text-only one, a file
  whose place isn't a safe path in the book (`DODPLocalPath`), one over plain
  http (a KADOS file address can carry the reader's name and password), and
  two files in one place or a file where another's folder goes. Files go to
  `Caches/DAISYOnline/<account/book>/<title>/`, each staged first in
  `<account/book>/.staging/` (outside the book, so no name in it can meet a
  staging one) and kept only at the size the library gave, so a download
  started again keeps what it has. The finished folder goes to
  `ImportOperation` with the holding folder as its owned root, and the DAISY
  import lands it; a cancel that arrives as the last file lands hands nothing
  over. The book screen says "Downloaded. Adding it to your library." while
  the import runs and "Added to your library." only once it ended with nothing
  failed (`ImportOutcome`, a dependency on the operation, since the library
  owns its completion block). One that didn't bring the book in (the library
  shows why in its own alert) offers Download again; the import has removed
  the files either way. A
  redirect drops the library's cookie and must stay https. `BackgroundKeepAlive`
  holds a background task for the run. VoiceOver hears each stage once
  (`DAISYOnlineBookViewModel.announcement`).
- Logs: every DAISY Online error is logged through `DODPLogDescription`, kind,
  operation and code only. Never a library's fault words (they can quote
  anything) and never an address; the file fetcher passes on a URLError's code
  alone, since the error keeps the address it failed on. A successful sign-in
  logs "session started" and nothing of the library's answers. A request
  describes itself by operation only (a list request adds its range): a
  book's or list's id says what the reader borrows and looks for.
- Not yet: `BGContinuedProcessingTask` for a download left running in the
  background, a label's `xml:lang` passed to VoiceOver, a library's audio
  labels, and books on the watch.

## Session-expired vs sign-in 401

Sign-in 401 = wrong credentials (different UX path). A mid-session
401/403 from a saved connection = `IntegrationError.sessionExpired`,
which only fires when `connection != nil`. The RootView alerts
special-case via `IntegrationError.isSessionExpired`.

## Task cancellation pattern

View-level `actionTask?.cancel()` on `onDisappear` AND
`try Task.checkCancellation()` inside the service immediately before
`connections.append` / `saveConnections` — both halves are required.
The inner check is load-bearing; without it, the in-flight sign-in
completes against a torn-down view and persists state for a connection
the user already cancelled.

## Pro-feature bypass policy

TestFlight bypasses are only for local/fork-owned features (icons,
themes). Progress sync needs none: it follows upstream's every-tier gate
(slice 4). Tortuga's paid-backend
features (cloud sync, data-usage section) stay gated — bypassing would
be theft of service AND the server validates entitlement independently
anyway.
