# Online timeline boundary (RDFZ-v1 proposal)

Not connected to a deployed school service. The base URL, actual server specification,
authorization behavior and account verification must be confirmed independently.
The shared HTTP transport is enabled only for an explicitly configured matching
protocol. No local seed, cached student data, offline approval, guessed host or
credentials are supplied here.

## Read projection
A request uses a stable scope, first/refresh/append, and opaque cursor/snapshot.
The server returns its authorized order, not rank scores or data to be filtered locally.
Each response carries matching scope and mode, a snapshot token, next cursor or null,
posts, explicit global revoked IDs with projection revisions, scope-only removed IDs,
and optional server-confirmed arrival events (ID and monotonic sequence; arrays are
required even when empty). Detail returns {post,revoked}. Mismatches fail closed;
class-only audience must match the verified session class. Refresh replaces the
current page or explicitly prepends a delta; append uses the same snapshot and may
not repeat a cursor. No fabricated offset or client-clock comparison. A reader below
the top keeps the prior authorized row order/coordinate on pure leading insertion
including simultaneous tail append. Permissions/removal take precedence. At most
three explicit, newly leading, visible arrival events play a finite cue, not
initial history or restored authorization.

Post projection: stable id, monotonic revision, author (stable ID, name, handle,
optional authenticated avatar media ID/role, following state and capabilities), text,
UTC createdAt, audience kind/resourceId, access (read, readReplies, reply, like,
repost, bookmark, share), like/repost/bookmark state and independent revisions,
replyCount, views and opaque server media refs. readReplies controls whether the
count and discussion are readable; reply is the distinct write permission; reply
true requires readReplies true. If readReplies false, replyCount must be null;
otherwise it is a nonnegative server count. A write restriction may not hide
authorized readable discussion. Revision increases for changes to body, author,
audience or capabilities; reaction/follow revisions increase for actual state/count
changes. A public response never includes inaccessible class metadata. The optional
student/teacher/schoolLeader role comes solely from the authenticated author
projection, never from local display name, chosen identity, or inferred class.

## Desired-state mutation
A desired-state operation carries a stable resource ID, kind (like/repost/bookmark/
following) and desired bool. Shared transport carries the original idempotency key.
Response exact kind, resourceId, mutationId, accepted, authoritative state
{active,revision,count?}, and explicit global revocations. Identity and actual
state must agree with the intent. HTTP success or generic ok is not a business ACK.
Requests serialized per resource/kind with latest target; no optimistic count/state.
Ambiguous timeout/malformed ACK retains original idempotency key for explicit retry,
not fake failure or blind duplicate. A newer verified projection supersedes older
receipt. A newly accepted, still-current false-to-true local like may issue a
single monotonic paint cue. Remote update, rejected action, stale ACK, recycled row,
authorization loss and session epoch replacement do not play success particles.
Following/unbookmark removal changes only its corresponding relationship list;
adding does not fabricate rows. Profile author projections must be decoded and bound
to captured session epoch. Expiry/logout purges projections, pending actions, reading
IDs and cues. Nothing is saved on disk.

## Integration API
CampusFeedRepository(session: CampusSessionController, codec: CampusFeedCodec)
state(scope), loadFirst(scope), refresh(scope), loadMore(scope), post(scope,id)
getPostDetail(id), static detailScope(id)
observeProfileAuthor(author,epoch:...), profileAuthor(id), forgetProfileAuthor(id)
mutate(scope,kind,resourceId,desired), retryMutation(kind,id)
pendingDesired(kind,id), isUncertain(kind,id), likeReceipt(id)

CampusOnlineFeedPage(repository,scope,onOpenPost,onOpenProfile,mediaBuilder?,
controller?,padding?,active=true)
CampusOnlinePostCard(repository,scope,postId,onOpenProfile,onOpenPost?,
onOpenReplies?,mediaBuilder?,active=true,showDivider=true)
Both reuse the flat PostTile with controlled acknowledged reactions, role projection,
and an authenticated media widget insertion. The feed also reuses actual brand
pull-to-refresh, finite server-confirmed arrival cue, reading preservation, and
opaque cursor pagination. Media ID never becomes a filesystem path or guessed URL.
Until supplied with authenticated media builder, a reference renders as real
attachment link, not a fabricated decoded preview. Legacy rendering defaults remain
for previous fixtures; this production page does not enter the old ForumStore.

## Validation
Exactly injected fixture server requests, not live campus service. Prior first
actual test run: 8 contract scenarios passed; one actual widget test found a real
missing ACK particle because the pending marker changed the glyph child structure.
The correction preserves the glyph State for pending→ack and uses a distinct
readReplies access flag. Preserve that failure log and report final run separately.
