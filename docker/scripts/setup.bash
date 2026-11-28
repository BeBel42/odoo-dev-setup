#!/usr/bin/env bash

set -eu

cd "$ODOO_DIR"

# a worktree inherits the git configuration of its parent repository, so the
# prompts can be skipped there (see "--setup-skip-git-config" in ./o)
SKIP_GIT_CONFIG="${SKIP_GIT_CONFIG:-0}"
if [[ $SKIP_GIT_CONFIG != 1 ]]; then
    read -rp 'Full name (used for `git config`): ' FULL_NAME
    read -rp 'Odoo n-gram (used for `git config`): ' NGRAM
fi

# clone and setup each project
for i in community enterprise upgrade upgrade-util documentation; do
    echo "Setting up $i project..."
    # community edition should be cloned from "odoo" git repo
    CLONE_URL="git@github.com:odoo/$([[ $i == 'community' ]] && echo "odoo.git" || echo "$i.git")"
    # NB: in a linked worktree, ".git" is a file, not a directory
    if [ ! -e "$ODOO_DIR/$i/.git" ]; then
        git clone "$CLONE_URL" "$ODOO_DIR/$i"
    fi

    # need to go into repo to setup git
    cd "$ODOO_DIR/$i"

    # To pass CLA runbot tests
    if [[ $SKIP_GIT_CONFIG != 1 ]]; then
        echo "Setting git user + email"
        git config user.name "$FULL_NAME ($NGRAM)"
        git config user.email "$NGRAM@odoo.com"
    fi

    if [[ $SKIP_GIT_CONFIG != 1 ]]; then
        # Check if the directory is already in the safe list
        if ! git config --global --get-all safe.directory | grep -q "$ODOO_DIR/$i"; then
            # If not, add it
            git config --global --add safe.directory "$ODOO_DIR/$i"
            echo "Added $ODOO_DIR/$i to safe.directory"
        else
            echo "$ODOO_DIR/$i is already in safe.directory"
        fi
    fi

    if [[ $i != "upgrade" ]] && [[ $SKIP_GIT_CONFIG != 1 ]]; then # "upgrade" has no dev repo for some reason
        # community edition should be pushed to "odoo" git repo
        DEV_URL="git@github.com:odoo-dev/$([[ $i == 'community' ]] && echo "odoo.git" || echo "$i.git")"
        git remote add dev $DEV_URL || echo "Skipping remote creation"
        git remote set-url --push origin you_should_not_push_on_this_repository
    fi

    # go back to main (root) dir
    cd "$ODOO_DIR"

    echo "Done setting up $i project..."
done

# symlink every odoo-provided skill into .agents/skills
mkdir -p "$ODOO_DIR/.agents/skills"
for dir in "$ODOO_DIR/community/skills"/*/; do
    [ -d "$dir" ] || continue # guard against empty skills directory
    name="$(basename "$dir")"
    # use relative links so they also resolve outside the container
    ln -sfn --relative "$dir" "$ODOO_DIR/.agents/skills/${name}-symlink"
done

# See https://github.com/odoo/odoo/wiki/Javascript-coding-guidelines#use-a-linter
cd "$ODOO_DIR/community/addons/web/tooling/"
mv "$ODOO_DIR/enable-eslint.bash" .
bash enable-eslint.bash
rm ./enable-eslint.bash

# create global venv and install dependencies
cd "$ODOO_DIR"
{ [ ! -d "$ODOO_DIR/venv" ] || [ -z "$(ls -A "$ODOO_DIR/venv")" ]; } && python3 -m venv "$ODOO_DIR/venv"

# Extra python dependencies that were missing in requirements.txt
packages=(
    "debugpy"
    "ipdb"
    "inotify"
    "pyyaml"
    "jsonschema"
    "pdfminer"                 # for attachment indexation of PDF documents
    "paramiko"                 # for l10n_be_hr_payroll
    "phonenumbers"             # for test_l10n_be_hr_payroll_account
    "websocket-client"         # for tests using a browser
    "pyjwt"                    # for l10n_be_hr_payroll
    "pdfminer.six"             # for attachment_indexation
    "google-api-python-client" # for cloud_storage_google
    "dbfread"                  # for account_winbooks_import
)
echo "Installing extra python dependencies in venv..."
"$ODOO_DIR/venv/bin/python3" -m pip install "${packages[@]}" 1>/dev/null

echo "Installing requirements.txt..."
exec "$ODOO_DIR/venv/bin/python3" -m pip install -r "$ODOO_DIR/community/requirements.txt" 1>/dev/null
