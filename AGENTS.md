# Obby mobile

A Flutter chat client for IRC on phones and tablets. The Rust engine
[obby-client](https://github.com/obbyworld/obby-client) speaks the protocol and owns the state. This app is the
transport, the storage, the media and the interface.

## Commands

| Command | Use |
|---|---|
| `make install` | get dependencies and turn on the git hooks |
| `make fix` | format and apply the analyzer's fixes |
| `make check` | run everything CI runs before it builds |
| `make server` | start a local Obby server with voice and uploads |

`make help` lists the rest.

## Layers

| Folder | Holds | May import |
|---|---|---|
| `lib/app` | app widget, router, theme, adaptive shell | everything |
| `lib/features/<name>` | screens and view models of one feature | `engine`, `data`, `ui` |
| `lib/engine` | the isolate that runs the engine, its sockets and timers | `data` |
| `lib/data` | database, settings, secrets, network fetches, push | none of the others |
| `lib/ui` | shared widgets | none of the others |

`test/architecture_test.dart` enforces this table and the network rule below.

## The engine's types are our types

`package:obby_client/types.dart` holds every command, event and model class, generated from the Rust code. Use them
directly in `engine`, `data` and `features`.

- We never copy, rename or wrap an engine type. A class of ours holds only what the engine does not know, such as
  folders or mutes.
- A `switch` over an engine type lists every case, without `default` or `_`. When we update the engine, the analyzer
  then points at everything new. The one exception is the worker in `lib/engine`, which names the events it needs, since
  `Session` goes through all of them.
- Protocol logic that is missing or wrong gets fixed in the engine, never worked around here.

## Never leak the reader's IP address

Anyone in a channel can post a URL, so showing a message must never touch the network.

- Every HTTP request goes through the fetcher in `lib/data/net`, which decides by origin and checks each redirect.
- Widgets, players, caches and webviews get bytes or a local file, never a URL from chat.
- An untrusted URL is a plain link. Opening any link asks first and shows the real destination.

## Security rules

- The password and other lasting credentials go only to the IRC server. A file host gets a one-time token.
- Text from a user, a link or the network goes to the engine as a parameter. We never build a raw IRC line from it.
- Network text is limited in length before layout, and is never shown as the app's own words.
- An encrypted chat never falls back to plain text unless the user decides so.

## Interface rules

- One entry point per action. Uploads, playback and running bots are one-line rows under the chat header.
- Text is a label or an imperative, in `lib/l10n/app_en.arb` with every language filled in.
- Touch targets are at least 48 by 48. Behaviour follows the input type, and width only decides the layout.
- Colours, sizes and type come from the theme in `lib/app/theme`.

## Code

- Prefer Flutter's own widget, then a package we already use, then our own code.
- A comment is one plain sentence with a reason the code cannot show.
- Test decisions with fixed inputs. Feed the engine IRC lines instead of mocking it.
- A commit message is one line: `type(scope): lowercase summary`.
- Review a change with `/review-change` before you commit it.
