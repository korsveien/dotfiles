# sb1u

Setup for the SpareBank 1 work laptop: Homebrew packages, git and npm configuration, and a
script that installs and links all of it.

## Contents

| File | Content |
|------|---------|
| `Brewfile` | Taps, formulae, casks and global npm packages. Generated with `brew bundle dump`. |
| `setup.sh` | Installs Homebrew and the Brewfile, runs `ln.sh`, links git and npm configuration, and checks the result. |
| `git/` | Optional. `gitconfig`, `config` and `ignore`. `setup.sh` links them to `~/.gitconfig` and `~/.config/git/`. |
| `npmrc` | Optional. `setup.sh` links it to `~/.npmrc`. It SHALL NOT contain tokens. |

## New laptop

1. Install Xcode Command Line Tools: `xcode-select --install`.
2. Make an SSH key and add it to GitHub. Authorize it for SSO in `sparebank1utvikling`:

   ```sh
   ssh-keygen -t ed25519 -C "$(whoami)@$(hostname -s)"
   gh auth login
   gh ssh-key add ~/.ssh/id_ed25519.pub --title "$(hostname -s)"
   ```

3. Clone the repo and run the script:

   ```sh
   git clone git@github.com:korsveien/dotfiles.git ~/dotfiles
   ~/dotfiles/sb1u/setup.sh
   ```

4. Import the GPG key for commit signing from 1Password:

   ```sh
   gpg --import <file>
   git commit --allow-empty -S -m test   # in a test repo
   ```

5. Run `provision-dev` for the JDK, Maven, kubectl, shifterctl and the other tools in `~/opt`.
6. Clone `team-bm-bedrift-claude` and run `install.py`.

`setup.sh` is idempotent. Run it again after a failed step. Casks can ask for the admin password.

## Update the Brewfile

Overwrite the file with the packages that are installed now:

```sh
brew bundle dump --file=~/dotfiles/sb1u/Brewfile --force
```

`bettertouchtool` and `zed` are added by hand at the end of the file. On the old laptop, the apps
updated themselves outside Homebrew, so `brew bundle dump` does not include them. Add them again
after a dump if they are missing.

Show installed packages that are not in the Brewfile. Add `--force` to uninstall them:

```sh
brew bundle cleanup --file=~/dotfiles/sb1u/Brewfile
```
