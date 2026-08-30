# flodesk-mcp

A multi-tenant [MCP](https://modelcontextprotocol.io) server for the
[Flodesk](https://flodesk.com) API, built on Rails 8.

Several people can each connect their own Flodesk account (or several), and
drive them from any MCP client. Credentials are stored per user and encrypted at
rest; MCP clients authenticate with OAuth 2.1.

## How it fits together

One Rails app plays three roles:

| Role | What it does |
| --- | --- |
| **Resource server** | `POST /mcp`, Streamable HTTP, stateless |
| **Authorization server** | Doorkeeper: `/oauth/authorize`, `/oauth/token`, `/oauth/register` |
| **Vault + UI** | Google sign-in, connect and verify Flodesk API keys |

Discovery is at `/.well-known/oauth-protected-resource` (RFC 9728) and
`/.well-known/oauth-authorization-server` (RFC 8414). Clients register
dynamically via RFC 7591.

## Tools

Read tools need the `flodesk:read` scope, writes need `flodesk:write`.

| Read | Write |
| --- | --- |
| `list_accounts` | `upsert_subscriber` |
| `list_segments` | `batch_upsert_subscribers` |
| `list_subscribers` | `add_subscriber_to_segments` |
| `get_subscriber` | `remove_subscriber_from_segments` |
| `list_custom_fields` | `add_subscriber_to_workflow` |
| `list_workflows` | `create_segment` |
| | `unsubscribe_subscriber` |

### Writes require confirmation

An MCP server cannot force a client to prompt the user — `destructiveHint` is
only a hint, and some clients ignore it. So approval is enforced server-side.
The first call to a write tool changes nothing and returns a token:

```
> upsert_subscriber(email: "ada@example.com")
Will create or update ada@example.com in 'Main List' (••••4821).
Nothing has been changed yet. Re-run with confirm: "cf_a91f…" to proceed.

> upsert_subscriber(email: "ada@example.com", confirm: "cf_a91f…")
Upserted ada@example.com in 'Main List' (••••4821).
```

The token is single-use and bound to the user, tool, account and arguments, so
it cannot be replayed or spent on a different write. The refusal names the
resolved account and last four digits — the information a human needs to catch
a wrong-account write before it happens.

## Which account does a tool use?

| `account` argument | Behaviour |
| --- | --- |
| omitted | the account flagged default |
| exact match (case-insensitive) | that account |
| substring matching one account | asks you to confirm with the exact nickname |
| substring matching several | refuses, and lists them |
| no match | refuses, and lists the valid nicknames |
| revoked account | says it needs reconnecting, rather than "unknown" |

## Getting started

Requires Ruby 3.4.7 (pinned in `.ruby-version`) and PostgreSQL.

```sh
bundle install
bin/rails db:prepare
bin/rails server
```

Add Google OAuth credentials:

```sh
bin/rails credentials:edit
```

```yaml
google:
  client_id: "…"
  client_secret: "…"
```

### Deploying

- **`MCP_ALLOWED_HOSTS`** must list your hostname. The MCP transport validates
  the `Host` header as DNS-rebinding protection and allows only loopback by
  default, so without this every request returns 403.
- `config/master.key` must be present. It decrypts the stored Flodesk API keys.
- The cache store must be shared across processes — confirmation tokens live
  there, so an in-process store breaks them under multiple workers.

## Security notes

- API keys use non-deterministic Active Record Encryption. Only the last four
  digits are ever rendered, logged or returned in an error.
- Tokens are audience-bound per RFC 8707: a token minted for a different MCP
  server is rejected even if otherwise valid.
- PKCE is required, S256 only.
- Doorkeeper's application admin UI and token introspection are both disabled.

## Development

```sh
bundle exec rspec
bundle exec rubocop
bundle exec brakeman
```

Design notes and the corrections found while building are in
[`docs/plans/`](docs/plans).

## Licence

MIT
