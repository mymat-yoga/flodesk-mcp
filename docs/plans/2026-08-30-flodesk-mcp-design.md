# Flodesk MCP Server — Design

**Date:** 2026-08-30
**Status:** Implemented. See "Corrections found during implementation" below.

A multi-tenant MCP server exposing the Flodesk API, built as a Rails 8 app that
stores per-user Flodesk credentials and authenticates MCP clients over OAuth 2.1.

## Decisions

| Decision | Choice |
|---|---|
| Transport | Hosted, multi-tenant Streamable HTTP mounted in Rails |
| MCP client auth | OAuth 2.1; Rails is both Resource Server and Authorization Server |
| Authorization Server | Doorkeeper 5.9 |
| Flodesk accounts | `User has_many :flodesk_accounts`, one flagged default |
| Tool surface | Read + write, split by OAuth scope |
| Human login | Google only, via OmniAuth |
| Database | PostgreSQL |

### Dependencies

```ruby
gem "rails",                  "~> 8.1"      # 8.1.3.1
gem "doorkeeper",             "~> 5.9"      # 5.9.6
gem "mcp",                    "~> 1.4"      # 1.4.0
gem "omniauth-google-oauth2", "~> 1.2"      # 1.2.2
gem "flodesk-rb", github: "mymat-yoga/flodesk-rb"  # NOT on RubyGems
```

`flodesk-rb` is unpublished, so it must be sourced from git. It requires
Ruby >= 3.2 and has no runtime dependencies.

## Architecture

One Rails app plays three separable roles.

```
Claude / MCP client
  | POST /mcp   Authorization: Bearer <access_token>
  v
+--------------------------- Rails 8 app ---------------------------+
|                                                                    |
|  (1) RESOURCE SERVER       (2) AUTHORIZATION SVR   (3) VAULT + UI |
|  Mcp::ServerController      Doorkeeper              Google login  |
|   - validate token           /oauth/authorize       FlodeskAccts  |
|   - assert audience          /oauth/token           (encrypted)   |
|   - assert scope             /oauth/register                      |
|   - build MCP::Server        consent screen                       |
|   - handle_request                                                |
|                                                                    |
|  DISCOVERY: /.well-known/oauth-protected-resource   (RFC 9728)    |
|             /.well-known/oauth-authorization-server (RFC 8414)    |
+--------------------------------------------------------------------+
                    | Flodesk::Client.new(api_key:)
                    v  api.flodesk.com
```

### Request lifecycle for `POST /mcp`

1. Doorkeeper resolves the bearer token. Missing or invalid returns **401**
   with a `WWW-Authenticate` challenge (see below). That header bootstraps the
   client's entire discovery flow.
2. Assert the token's audience is this server (RFC 8707). A validly-signed
   token minted for a different resource MUST be rejected. This is the
   confused-deputy defence.
3. Assert the required scope for the requested tool. Insufficient scope
   returns **403** with `error="insufficient_scope"`.
4. Build the server per request and delegate to the transport:

```ruby
class Mcp::ServerController < ActionController::API
  def create
    server = MCP::Server.new(
      name: "flodesk",
      version: Flodesk::Mcp::VERSION,
      tools: Flodesk::Mcp::Tools.all,
      server_context: {
        user_id: doorkeeper_token.resource_owner_id,
        scopes:  doorkeeper_token.scopes.to_a,
      },
    )
    transport = MCP::Server::Transports::StreamableHTTPTransport.new(
      server, stateless: true, serve_subscriptions_listen: false
    )
    status, headers, body = transport.handle_request(request)
    render(json: body.first, status:, headers:)
  end
end
```

### Structural rule: tools receive identity, not clients

`server_context` carries a `user_id`, never a live `Flodesk::Client` and never a
plaintext API key. Tools resolve the account and decrypt the key at point of
use. This keeps decrypted secrets short-lived and keeps tools unit-testable
with no OAuth or HTTP machinery.

## Data model

```ruby
create_table :users do |t|
  t.string :google_uid, null: false   # unique index
  t.string :email,      null: false   # unique index
  t.string :name
  t.string :avatar_url
  t.timestamps
end

create_table :flodesk_accounts do |t|
  t.references :user, null: false, foreign_key: true, index: true
  t.string   :nickname,      null: false  # what the LLM addresses it by
  t.text     :api_key,       null: false  # Active Record Encryption
  t.string   :api_key_last4, null: false  # UI display only, never the key
  t.boolean  :is_default,    null: false, default: false
  t.datetime :verified_at                 # last successful live call
  t.datetime :revoked_at                  # soft-disable after repeated 401s
  t.timestamps
end
add_index :flodesk_accounts, [:user_id, :nickname], unique: true
add_index :flodesk_accounts, :user_id, unique: true, where: "is_default"
```

The partial unique index makes "exactly one default per user" a database
invariant rather than a callback. Two concurrent "make this default" requests
cannot both succeed.

```ruby
class FlodeskAccount < ApplicationRecord
  encrypts :api_key   # non-deterministic
end
```

Non-deterministic encryption is correct here: the key is never queried by
value, and non-deterministic mode resists the equality-inference leak that
deterministic encryption permits.

`api_key_last4` exists so the UI, logs and error messages can identify a key
without the value ever appearing in a log line, exception or API response.

**Correction:** Doorkeeper 5.9.6 does *not* support RFC 8707. The `resource`
parameter is carried from `/oauth/authorize` onto the grant and then the token
via Doorkeeper's `custom_access_token_attributes` hook, with matching `resource`
columns on `oauth_access_grants` and `oauth_access_tokens`. The column is named
for the RFC parameter because Doorkeeper slices custom attributes by param name.

## OAuth and spec compliance

Per the current MCP authorization spec, an MCP server is an OAuth 2.1
**Resource Server**. The Authorization Server may be co-hosted, and here it is.

**Doorkeeper provides:** `/oauth/authorize`, `/oauth/token`, PKCE (via the
`doorkeeper:pkce` generator), refresh tokens, consent screen, scope enforcement.
It does *not* provide RFC 8707 audience binding; see the correction above.

**We implement three things it does not:**

### 1. Protected Resource Metadata (RFC 9728) — a hard MUST

```
GET /.well-known/oauth-protected-resource

{
  "resource": "https://mcp.example.com/mcp",
  "authorization_servers": ["https://mcp.example.com"],
  "scopes_supported": ["flodesk:read", "flodesk:write"],
  "bearer_methods_supported": ["header"]
}
```

### 2. The 401 / 403 challenges

```
HTTP/1.1 401 Unauthorized
WWW-Authenticate: Bearer resource_metadata="https://mcp.example.com/.well-known/oauth-protected-resource",
                         scope="flodesk:read"

HTTP/1.1 403 Forbidden
WWW-Authenticate: Bearer error="insufficient_scope",
                         scope="flodesk:write",
                         resource_metadata="https://mcp.example.com/.well-known/oauth-protected-resource"
```

### 3. Client registration

The spec now marks Dynamic Client Registration (RFC 7591) as `MAY` and
deprecated, preferring Client ID Metadata Documents. Deployed clients today
still use DCR. We implement **DCR at `/oauth/register`** for interop, behind a
single `client_id` resolver so CIMD can be added as a second branch later
rather than a rewrite.

### Doorkeeper configuration

```ruby
Doorkeeper.configure do
  resource_owner_authenticator do
    Current.user || redirect_to("/auth/google_oauth2", allow_other_host: false)
  end
  default_scopes  :"flodesk:read"
  optional_scopes :"flodesk:write"
  use_polymorphic_resource_owner
  grant_flows %w[authorization_code]
  force_pkce
end
```

`force_pkce` is required: OAuth 2.1 mandates PKCE, and public clients such as
Claude Desktop have no client secret.

## Tool layer

A single base class owns scope checking, account resolution and error
translation, keeping individual tools to roughly five lines each.

```ruby
class ApplicationTool < MCP::Tool
  class << self
    def required_scope = "flodesk:read"   # write tools override

    def with_client(server_context, account_name)
      authorize!(server_context)
      resolution = AccountResolver.new(server_context[:user_id]).resolve(account_name)
      yield Flodesk::Client.new(api_key: resolution.account.api_key, app_name: APP_NAME), resolution
    rescue Flodesk::Error => e
      ErrorTranslator.call(e, resolution&.account)
    end
  end
end
```

| `flodesk:read` | `flodesk:write` |
|---|---|
| `list_accounts` (local only) | `upsert_subscriber` |
| `list_subscribers` / `get_subscriber` | `batch_upsert_subscribers` |
| `list_segments` | `add_` / `remove_subscriber_segments` |
| `list_custom_fields` | `add_subscriber_to_workflow` |
| `list_workflows` | `create_segment` / `create_custom_field` |
| `list_campaigns` | `unsubscribe_subscriber` (destructive) |

### Error translation

Errors must never leak the API key or raw upstream bodies.

| Flodesk error | Surfaced as |
|---|---|
| `AuthenticationError` | "Credentials for 'Main List' (....4821) were rejected — reconnect at /accounts". Also stamps `revoked_at`. |
| `RateLimitError` | Retry-after surfaced so the model can back off. |
| `NotFoundError` | Plain not-found, no upstream body. |
| `PartialFailureError` | Avoided: batch calls use `raise_on_failure: false` and return both successes and failures. |

`batch_upsert` returning 200 while silently dropping rows is exactly the
failure an LLM will not notice, so partial results are always reported
explicitly.

## Account resolution

`nil` below means the LLM omitted the `account:` argument.

| `name` | User's accounts | Behaviour |
|---|---|---|
| `nil` | any | Use the `is_default` account. |
| exact match (case-insensitive) | — | Use it. |
| fuzzy substring, one hit | — | Use it, **but require confirmation**. |
| fuzzy substring, many hits | — | Raise `AmbiguousMatch`. |
| no match | — | Raise `UnknownAccount`, listing valid nicknames. |

```ruby
class AccountResolver
  Resolution = Data.define(:account, :fuzzy)

  def initialize(user_id)
    @accounts = User.find(user_id).flodesk_accounts.active.to_a
  end

  def resolve(name)
    return Resolution.new(account: default!, fuzzy: false) if name.blank?

    if (exact = @accounts.find { |a| a.nickname.casecmp?(name) })
      return Resolution.new(account: exact, fuzzy: false)
    end

    near = @accounts.select { |a| a.nickname.downcase.include?(name.downcase) }
    raise UnknownAccount, unknown_message(name)         if near.empty?
    raise AmbiguousMatch, ambiguous_message(name, near) if near.size > 1

    Resolution.new(account: near.sole, fuzzy: true)
  end
end
```

Exact matching is case-insensitive so `"main list"` does not trigger a
needless confirmation. A fuzzy match hitting two accounts raises rather than
guessing, because "Client A" / "Client A Archive" is where guessing is most
expensive.

Unmatched names raise with the list of valid nicknames so the model
self-corrects instead of retrying blindly.

## Confirmation gate

An MCP server cannot force client-side approval — `destructiveHint` is a hint
and some clients ignore it. Approval is therefore enforced server-side.

Two triggers require confirmation: **any write**, and **any fuzzy account
match**.

```
call 1: upsert_subscriber(email: "ada@x.com")
   -> refused: "Will upsert ada@x.com into 'Main List' (....4821).
                Not yet executed. Re-call with confirm: "cf_a91f..." to proceed."
call 2: upsert_subscriber(email: "ada@x.com", confirm: "cf_a91f...")
   -> executed
```

The token is an HMAC over `(user_id, tool, canonical_args, account_id)`, held
in the Rails cache with a ~5 minute TTL, and **single use**.

- HMAC means the model cannot fabricate a token.
- Single use prevents replaying one token into two writes.
- Binding the arguments means changing the email after obtaining a token
  forces re-confirmation.

The refusal message names the resolved account and last-4 explicitly, which is
the information a human needs to catch a wrong-tenant write.

`destructiveHint` is still set on `unsubscribe_subscriber` as a complementary
signal for clients that honour it.

MCP elicitation was considered as an alternative but rejected: client support
is uneven and a tool depending on it degrades silently.

## Testing

All work is test-first per the red-green TDD rule. Because tools never touch
HTTP, the layers test independently.

- **Tool unit tests** — call `Tool.call(args, server_context:)` directly with
  Flodesk stubbed via WebMock. No OAuth, no controller.
- **Resolver tests** — every row of the resolution table, plus ambiguous fuzzy
  matches and revoked accounts.
- **Request specs** — the conformance details that are easy to get subtly
  wrong: the 401 `WWW-Authenticate` shape, the RFC 9728 document, rejection of
  a token minted for a different `resource`, and a `flodesk:read` token hitting
  a write tool returning 403 `insufficient_scope`.
- **`OmniAuth.config.test_mode`** with a mock auth hash, since Google-only
  login otherwise blocks every integration test.

### Second-pass cases (walk the path twice)

- A confirm token replayed twice must fail the second time.
- Two concurrent requests setting `is_default` — the partial index must reject
  one.
- A key revoked at Flodesk mid-session must degrade to a clear reconnect
  message, not a stack trace.
- Tool called with `[]` / `nil` / empty-string arguments.

## Build order

Six increments, each independently shippable. Steps 1-3 have no MCP dependency
and cannot be blocked by SDK surprises.

1. Rails 8 skeleton, PostgreSQL, Google login
2. `FlodeskAccount` vault, encryption, connect/verify UI
3. `AccountResolver` (pure logic, no HTTP)
4. Doorkeeper, discovery endpoints, 401/403 challenges
5. `/mcp` controller and read tools
6. Confirmation gate and write tools

## Open items

- Confirm the exact `annotations` DSL against `mcp` 1.4.0 at build time.
- Decide whether to add Client ID Metadata Document support alongside DCR.
- Rate limiting on `/mcp` per token.

## Corrections found during implementation

Recorded because each changed the design or would have caused a production
failure.

1. **Doorkeeper has no RFC 8707 support.** An early note claimed 5.9 supported
   resource indicators natively. It does not. The audience is carried through
   `custom_access_token_attributes` and asserted on every `/mcp` request.

2. **`flodesk-rb` is not auto-required.** The gem is named `flodesk-rb` but its
   entry file is `flodesk.rb`, so Bundler never loaded it and `Flodesk` was
   undefined at runtime. The Gemfile now says `require: "flodesk"`.

3. **The MCP transport blocks non-loopback hosts.** `StreamableHTTPTransport`
   validates the `Host` header against a loopback-only default as DNS rebinding
   protection, so a hosted deployment 403s every request until `allowed_hosts:`
   is configured. Set via `MCP_ALLOWED_HOSTS`. It must be an explicit allowlist:
   deriving it from the request would let an attacker choose it.

4. **SDK annotation defaults are pessimistic.** `MCP::Tool::Annotations` defaults
   to `destructive_hint: true` and `read_only_hint: false`, so a read tool that
   omits annotations is advertised to clients as destructive. A spec asserts
   every read tool declares itself.

5. **`Flodesk::Workflow` has no `status`.** It exposes only `:id`, `:name` and
   `:raw`, so the first draft of `list_workflows` would have raised.

6. **Both 401 and 403 map to `AuthenticationError`.** Under the immediate-revoke
   policy, a permissions or plan problem on a valid key revokes the account.
   Accepted: both need user action.

7. **Concurrent first sign-in.** Two simultaneous sign-ins both insert and the
   loser hits the unique index. `User.from_google_auth` retries once.

8. **The test environment defaults to `:null_store`.** Confirmation tokens live
   in the cache, so tests use `:memory_store`. In production the store must be
   shared across workers — Solid Cache is, an in-process store would not be.

## Deviations from the original design

- `use_polymorphic_resource_owner` was dropped as unnecessary; the resource
  owner is always a `User`.
- A fuzzy account match is never acted on even with a confirmation token; it
  asks for the exact nickname instead. Simpler, and strictly safer.
- Client ID Metadata Documents are still not implemented. DCR is in place and
  client resolution is isolated so CIMD can be added as a second branch.
