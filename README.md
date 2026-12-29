# nvm-follow

`cd` into a project and nvm is already on the right Node. It reads the file the project has, whichever of the three it is:

1. `.nvmrc`
2. `.node-version`
3. `"engines": { "node": ">=18 <21" }` in `package.json`

One shell file for bash and zsh, on top of the nvm you already use. No Node, Python or `jq` needed to run it.

```console
~ $ cd shop-api
nvm-follow: Node v18.20.8, because /home/you/shop-api/.nvmrc says "18"
~/shop-api $ cd ../web
nvm-follow: Node v20.19.5, because /home/you/web/package.json says ">=18 <21"
~/web $ cd
nvm-follow: back to v22.20.0
```

## Install

```sh
git clone https://github.com/z00mggwp/nvm-follow ~/.nvm-follow
```

Then add this to `~/.bashrc` or `~/.zshrc`, **after** the lines that load nvm:

```sh
. ~/.nvm-follow/nvm-follow.sh
```

Open a new terminal. To remove it, delete that line and the folder.

## How it behaves

- The nearest directory wins, looking upwards from where you are. In one directory the order is the list above.
- A version or alias (`18`, `v20.11.1`, `lts/iron`, `node`) is resolved by nvm among what you have installed.
- An `engines` range takes the newest installed version that fits. If the active one already fits, nothing changes.
- **It never installs anything.** If no installed version matches, it says so and leaves Node as it is.
- Project files are only read as text. Nothing in them is executed, and a value with unexpected characters is never handed to nvm.
- When you leave a project it goes back to what you had, unless you ran `nvm use` yourself in the meantime.
- `nvm-follow` shows which file is deciding here. `nvm-follow now` applies it again.
- `NVM_FOLLOW_QUIET=1` silences the messages.

## Why another one?

Two requests on nvm itself have been open since 2015: [read `.node-version`](https://github.com/nvm-sh/nvm/issues/794) and [use `engines` from `package.json`](https://github.com/nvm-sh/nvm/issues/651). What you can use today, as checked in December 2026:

| | Reads | Catch |
|---|---|---|
| [nvm README snippets](https://github.com/nvm-sh/nvm#deeper-shell-integration) | `.nvmrc` | Copied into your rc file by hand; they run `nvm install` when the version is missing |
| [nvshim](https://github.com/iamogbz/nvshim) | `.nvmrc` | A Python package that shims `node`; its README says `nvm use` then has no effect |
| [avn](https://github.com/wbyoung/avn) + [avn-nvm](https://github.com/wbyoung/avn-nvm) | `.node-version` | Installed as global npm packages; last changes 2019 and 2020 |
| [zsh-auto-nvm-use](https://github.com/Sparragus/zsh-auto-nvm-use) | `.nvmrc` | zsh only |
| [nvm-auto](https://github.com/wszydlak/nvm-auto) | `engines` | A command you run yourself in each project |

If you are happy to replace nvm altogether, [fnm](https://github.com/Schniz/fnm) and [Volta](https://github.com/volta-cli/volta) are good choices. This is for people who want to keep nvm.

## Limits

- bash and zsh only, not fish.
- Prerelease tags in ranges are ignored (`>=20.0.0-rc.1` is read as `>=20.0.0`).

## Tests

```sh
NVM_SRC=~/.nvm node --test test/*.test.js
```

The tests run the real `nvm.sh` in a temporary directory with stand-in Node binaries, in both shells.
