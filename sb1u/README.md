# sb1u

Setup for the SpareBank 1 work laptop: Homebrew packages, git and npm configuration, and a
script that installs and links all of it.

## Contents

| File | Content |
|------|---------|
| `Brewfile` | Taps, formulae, casks and global npm packages. Generated with `brew bundle dump`. |
| `setup.sh` | Installs the Brewfile, runs `ln.sh`, links git and npm configuration, starts fish from zsh, and checks the result. It does not use `sudo`. |
| `git/` | Optional. `gitconfig`, `config` and `ignore`. `setup.sh` links them to `~/.gitconfig` and `~/.config/git/`. |
| `npmrc` | Optional. `setup.sh` links it to `~/.npmrc`. It SHALL NOT contain tokens. |

## New laptop

The user on the laptop has no admin rights. Install Homebrew from Self Service+. The official
installer needs `sudo`.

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

7. Run `setup.sh` again. provision-dev and `install.py` add lines to `~/.zshrc`, and the
   script moves the line that starts fish back to the end.

`setup.sh` is idempotent. Run it again after a failed step.

### Without admin rights

- Casks go to `~/Applications`, because only admins can write to `/Applications`. The script
  sets `HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"`, which is the same value that
  provision-dev uses. A cask that installs a `.pkg` needs admin rights. The Brewfile has no such
  casks now.
- zsh stays the login shell. provision-dev requires zsh, and `chsh` to fish needs `sudo` to add
  fish to `/etc/shells`. The last line in `~/.zshrc` runs `exec fish` in interactive shells, so
  fish gets the environment that provision-dev sets in zsh.

## Update the Brewfile

Overwrite the file with the packages that are installed now:

```sh
brew bundle dump --file=~/dotfiles/sb1u/Brewfile --force
```

`zed` is added by hand at the end of the file. On the old laptop, Zed updated itself outside
Homebrew, so `brew bundle dump` does not include it. Add it again after a dump if it is missing.

Show installed packages that are not in the Brewfile. Add `--force` to uninstall them:

```sh
brew bundle cleanup --file=~/dotfiles/sb1u/Brewfile
```
