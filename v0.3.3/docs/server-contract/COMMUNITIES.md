# Server community front-end integration preview

Independent additions to da1a91b6b4df; shared CampusBackend d6160366345e496b1ad7c0a2ccd5130f1d48bf019830f3bf733ea441e183388b required. No old ForumStore, local demonstration, live origin, or guessed real backend.

- CampusCommunityPage and detail use the authenticated CampusSessionController; `postBuilder`, `onOpenPost`, `onCompose` are optional production hooks.
- CampusServiceStatusPage configuration is read-only unless a deliberate external provisioning callback is injected; explicit health request requires `{ready:true}`.
- Proposed RDFZ v1 contracts: pages `{items,nextCursor?}`; detail/mutation `{community:{id,name,intro,listed,membership,permissions,memberCount?,ownerId?,revision?}}`; members `{id,displayName,handle?,avatarMediaId?,membership}`; posts include server `id` and matching `communityId`; delete `{id,deleted:true}`. Membership is one of none/pending/member/moderator/owner. All capabilities are service flags. Create sends name/intro/listed and mutation ID only; update/delete also revision.
- Exact production lock, target static analysis 0 on first source. Actual Flutter synthetic transport test 6/6 (2026-12-26); no external connection/SMS/physical phone. The fixture-only debug ribbon is visible in raw screenshots, not part of the app production design. These images contain synthetic names and data. No real backend URL or protocol agreement yet.
