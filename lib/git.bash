#!/usr/bin/env bash

# git helpers for the odoo repositories, meant to be sourced by other scripts
# requires lib/log.bash
#
# expected globals:
#   project_dir, community_dir, enterprise_dir, upgrade_dir
#   pull_branch, pull_upgrade
#   checkout_branch, checkout_community, checkout_enterprise, checkout_upgrade
#   detach_checkout

# warn (but do not fail) when the repo at $1 has staged or unstaged changes
# untracked files are ignored on purpose
warn_if_repo_dirty() {
    local repo="$1" changes
    changes="$(git -C "$repo" status --porcelain --untracked-files=no)"
    if [[ -n "$changes" ]]; then
        print_warning "uncommitted changes in $repo (the new worktree is made from HEAD):
$changes"
    fi
}

# refuse to create a worktree at the path $1 when something is already there
ensure_worktree_dest_is_free() {
    local dest="$1"
    [[ -e "$dest" ]] || return 0
    print_error "\"$dest\" already exists, refusing to create a worktree there."
    exit 1
}

# name of the branch a worktree at the path $1 is put on: the name of its
# directory, e.g. ".../20.0-hr_payroll-fix-mlef" -> "20.0-hr_payroll-fix-mlef"
worktree_branch_name() {
    basename "$(realpath -m -- "$1")"
}

# create a detached worktree of the repository $1 at the path $2
add_detached_worktree() {
    local repo="$1" dest="$2"
    ensure_worktree_dest_is_free "$dest"
    warn_if_repo_dirty "$repo"
    echo "Creating detached worktree of $repo at $dest..."
    git -C "$repo" worktree add --detach "$dest" HEAD
}

# create a worktree of the repository $1 at the path $2, on the branch named
# after the directory of $2: the branch is reused when it already exists, else
# it is started at the HEAD of $1
add_branch_worktree() {
    local repo="$1" dest="$2" branch
    ensure_worktree_dest_is_free "$dest"
    warn_if_repo_dirty "$repo"

    branch="$(worktree_branch_name "$dest")"
    if git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"; then
        echo "Creating worktree of $repo at $dest on the existing branch $branch..."
        git -C "$repo" worktree add "$dest" "$branch"
    else
        echo "Creating worktree of $repo at $dest on the new branch $branch..."
        git -C "$repo" worktree add -b "$branch" "$dest" HEAD
    fi
}

# every direct subdirectory of $1 that is a git repository
list_sub_repositories() {
    local src="$1" dir
    for dir in "$src"/*/; do
        [[ -e "$dir/.git" ]] || continue
        basename "$dir"
    done
}

# create a worktree of the root repository $1 (and of each of its sub
# repositories) at the path $2, then set the new worktree up
# the root worktree is put on the branch named after $2, the sub repositories
# are left detached: each of them carries its own odoo version
create_worktrees() {
    # paths, relative to the source worktree, symlinked into the new one
    local symlinked_paths=(
        "venv"
    )
    local src dest name path
    src="$(cd -- "$1" &>/dev/null && pwd)"
    dest="$2"
    # a bare name is created next to the source worktree
    [[ "$dest" != */* ]] && dest="$(dirname "$src")/$dest"

    add_branch_worktree "$src" "$dest"
    dest="$(cd -- "$dest" &>/dev/null && pwd)"

    for name in $(list_sub_repositories "$src"); do
        add_detached_worktree "$src/$name" "$dest/$name"
    done

    for path in "${symlinked_paths[@]}"; do
        echo "Symlinking ./$path to the one of $src..."
        rm -rf -- "$dest/$path" # in case the dir already exists
        ln -sfn "$src/$path" "$dest/$path"
    done

    echo "Worktree ready: $dest"
}

# changes that removing the worktree at $1 would throw away, one line per change
# the repositories $2... are its sub repositories: being separate repositories,
# git reports them as untracked files in $1, which is not a change of $1
list_worktree_changes() {
    local dest="$1" name excludes=()
    shift
    for name in "$@"; do
        excludes+=(":(exclude)$name")
    done
    git -C "$dest" status --porcelain -- "${excludes[@]}"
}

# refuse to remove the worktree at $1 as long as it holds changes that would be
# lost: edits of tracked files, staged changes and untracked files alike
# a worktree that is not there has nothing to lose
# the repositories $2... are its sub repositories, see list_worktree_changes
ensure_worktree_is_clean() {
    local dest="$1" changes
    shift
    [[ -d "$dest" ]] || return 0

    changes="$(list_worktree_changes "$dest" "$@")"
    [[ -z "$changes" ]] && return 0

    print_error "refusing to remove the worktree $dest, it holds changes that would be lost:
$changes"
    return 1
}

# unregister the worktree at $1 of the repository $2 and delete its directory
remove_worktree() {
    local dest="$1" repo="$2"
    if [[ ! -d "$dest" ]]; then
        echo "no worktree at $dest, skipping"
        return 0
    fi

    echo "Removing the worktree $dest..."
    # git sees the sub repositories of the worktree as untracked files and would
    # refuse the removal; they are removed on their own, beforehand
    git -C "$repo" worktree remove --force "$dest"
}

# remove the worktree at the path $2 of the root repository $1, as well as the
# worktrees of its sub repositories: git refuses to remove a worktree that still
# contains one
remove_worktrees() {
    local src="$1" path="$2" dest name dirty=0 sub_repos=()
    # relative paths are taken from the project directory, where the script runs
    dest="$(realpath -m -- "$path")"
    mapfile -t sub_repos < <(list_sub_repositories "$src")

    # check everything upfront: refusing the removal once the sub repositories
    # are gone would leave the worktree half removed
    for name in "${sub_repos[@]}"; do
        ensure_worktree_is_clean "$dest/$name" || dirty=1
    done
    ensure_worktree_is_clean "$dest" "${sub_repos[@]}" || dirty=1
    [[ $dirty = 0 ]] || return 1

    # the sub repositories have to go first, git refuses to remove a worktree
    # that still holds one
    for name in "${sub_repos[@]}"; do
        remove_worktree "$dest/$name" "$src/$name"
    done
    remove_worktree "$dest" "$src"
}

# paths of the worktrees of $1 that git considers prunable
list_prunable_worktrees() {
    local repo="$1" line path=""
    while read -r line; do
        case "$line" in
        worktree\ *) path="${line#worktree }" ;;
        prunable\ *) [[ -n "$path" ]] && echo "$path" ;;
        esac
    done < <(git -C "$repo" worktree list --porcelain)
}

# drop the registrations of the worktrees of $1 whose directory is gone
# worktrees that still exist on disk are left untouched
# $2 is the directory the reported paths are displayed relative to
# reports one line per repository, e.g. "community: removed 16.0/community"
prune_repository_worktrees() {
    local repo="$1" base="$2" path paths=()
    while read -r path; do
        [[ -n "$path" ]] && paths+=("${path#"$base"/}")
    done < <(list_prunable_worktrees "$repo")

    if [[ ${#paths[@]} -eq 0 ]]; then
        echo "$(basename "$repo"): nothing to prune"
        return 0
    fi
    echo -e "$(basename "$repo"): removed \033[1;34m${paths[*]}\033[0m"
    git -C "$repo" worktree prune
}

# prune the stale worktrees of the root repository $1 and of its sub repositories
prune_worktrees() {
    local src base name
    src="$(cd -- "$1" &>/dev/null && pwd)"
    # the worktrees live next to the source one, hence the parent directory
    base="$(dirname "$src")"

    prune_repository_worktrees "$src" "$base"
    for name in $(list_sub_repositories "$src"); do
        prune_repository_worktrees "$src/$name" "$base"
    done
}

# worktrees the sync must leave alone: absolute paths, or paths relative to
# the directory the source worktree lives in (the worktrees sit next to it)
sync_worktree_blacklist=(
    "notes"
)

# whether the worktree at the path $1 is blacklisted
# $2 is the directory the blacklist paths are relative to
is_blacklisted_worktree() {
    local path="$1" base="$2" entry
    path="$(realpath -m -- "$path")"
    for entry in "${sync_worktree_blacklist[@]}"; do
        [[ "$entry" = /* ]] || entry="$base/$entry"
        [[ "$path" = "$(realpath -m -- "$entry")" ]] && return 0
    done
    return 1
}

# every worktree of the repository $1, except the repository itself and the
# blacklisted ones
list_other_worktrees() {
    local repo="$1" self base line path
    self="$(cd -- "$repo" &>/dev/null && pwd)"
    base="$(dirname "$self")"
    git -C "$repo" worktree list --porcelain | while read -r line; do
        [[ "$line" = worktree\ * ]] || continue
        path="${line#worktree }"
        [[ "$path" = "$self" ]] && continue
        is_blacklisted_worktree "$path" "$base" && continue
        echo "$path"
    done
}

# stash the staged and unstaged changes of the repository $1, if any
# echoes the random id of the created stash, so it can be popped back later on
stash_worktree_changes() {
    local repo="$1" stash_id
    git -C "$repo" diff --quiet HEAD -- && return 0

    # the random part lets us pop that exact stash, whatever was pushed meanwhile
    stash_id="$(basename "$repo")_sync-stash_$(head -c 16 /dev/urandom | md5sum | cut -d' ' -f1)"
    print_warning "uncommitted changes in $repo, stashing them as \"$stash_id\":
$(git -C "$repo" status --porcelain --untracked-files=no)"
    git -C "$repo" stash push --message "$stash_id" >/dev/null
    echo "$stash_id"
}

# pop the stash created by stash_worktree_changes in the repository $1
# $2 is the id it echoed: when empty, there is nothing to pop
unstash_worktree_changes() {
    local repo="$1" stash_id="$2" stash_ref
    [[ -z "$stash_id" ]] && return 0

    stash_ref="$(git -C "$repo" stash list | grep -F "$stash_id" | head -n1 | cut -d: -f1)"
    if [[ -z "$stash_ref" ]]; then
        print_warning "could not find back the stash \"$stash_id\" in $repo."
        return 0
    fi
    echo "Restoring the stashed changes of $repo..."
    # a conflicting pop leaves the stash in place on purpose: nothing is lost
    git -C "$repo" stash pop "$stash_ref" ||
        print_warning "could not restore \"$stash_id\" in $repo, it is kept in the stash list."
}

# move the worktree $1 onto the commit $2
# the worktree is rebased, detached or not, so the commits it carries are
# replayed on top of $2 instead of being thrown away
# staged and unstaged changes are stashed beforehand and popped afterwards
sync_worktree_to() {
    local repo="$1" commit="$2" name stash_id
    # only used to tell the user what is being rebased
    name="$(git -C "$repo" symbolic-ref --quiet --short HEAD || echo "detached HEAD")"
    stash_id="$(stash_worktree_changes "$repo")"

    echo "Rebasing $name ($repo) onto $commit..."
    # a failed rebase is left as is: the user has to resolve it
    git -C "$repo" rebase "$commit" || {
        print_warning "the rebase of $name ($repo) failed. Resolve it (or run \"git rebase --abort\")${stash_id:+, then run \"git stash pop\" to get \"$stash_id\" back}."
        return 0
    }

    unstash_worktree_changes "$repo" "$stash_id"
}

# rebase every other worktree of the root repository $1 onto the HEAD of $1
# the sub repositories are left alone: each worktree keeps its own odoo version
sync_worktrees() {
    local src worktree commit
    src="$(cd -- "$1" &>/dev/null && pwd)"
    commit="$(git -C "$src" rev-parse HEAD)"

    for worktree in $(list_other_worktrees "$src"); do
        echo "Syncing the worktree $worktree..."
        sync_worktree_to "$worktree" "$commit"
    done

    echo "Done syncing the worktrees of $src."
}

# warn when community and enterprise are on different branches
warn_user_if_needed() {
    cd "$project_dir/community" &&
        community_branch=$(git rev-parse --abbrev-ref HEAD)
    cd "$project_dir/enterprise" &&
        enterprise_branch=$(git rev-parse --abbrev-ref HEAD)
    cd "$project_dir"
    if ! [[ "$community_branch" == "$enterprise_branch" ]]; then
        echo -e "\e[33m" # start yellow text
        echo -e "\033[1;33mWarning\033[0m: community and enterprise branches differ.
	community_branch=$community_branch
	enterprise_branch=$enterprise_branch" 1>&2
        echo -e "\e[0m" # end yellow text
    fi
}

# checkout $1 (target repo) to the commit closest in time to $2's HEAD commit
sync_repo_commit() {
    if [ "$#" -ne 2 ]; then
        echo "Error for $0: two arguments should be passed:
$0 <source_repository> <target_repository>" >&2
        exit 1
    fi

    target_repository="$1"
    source_repository="$2"
    commit_sha=$(git -C "$source_repository" rev-parse HEAD)

    # Get commit timestamp
    timestamp=$(git -C "$source_repository" show -s --format=%ct "$commit_sha")
    timestamp_minute=$(((timestamp / 60 + 1) * 60))
    echo "Commit $commit_sha has timestamp: $timestamp_minute"

    # Find closest commit in before this timestamp in target_repository
    matching_commit=$(git -C "$target_repository" rev-list master --timestamp | awk -v ts="$timestamp_minute" '$1 < ts {print $2, $1}' | sort -k2 -nr | head -n1 | cut -d' ' -f1)

    if [ -z "$matching_commit" ]; then
        echo "❎ No commit found before $timestamp_minute in $target_repository" >&2
        exit 1
    fi

    matching_timestamp=$(git -C "$target_repository" show -s --format=%ct "$matching_commit")

    echo "✔ Source repository: $source_repository"
    echo "  ➡ Checkout on $commit_sha (ts: $timestamp_minute)"
    echo "✔ Target repository : $target_repository"
    echo "  ➡ Closest commit: $matching_commit (ts: $matching_timestamp)"

    git -C "$target_repository" checkout "$matching_commit"
    echo "✅ Checked out $target_repository to match $source_repository."
}

# rebase the current branch of the repository in the cwd onto $1
# unstaged changes are stashed beforehand and popped afterwards
# uses the pull_branch global: when 1, $1 is pulled before rebasing onto it
rebase_current_branch() {
    # Define the target branch
    target_branch=$1

    # Get the current branch name
    current_branch=$(git rev-parse --abbrev-ref HEAD)

    if ! git diff-index --quiet HEAD --; then
        echo "Stashing uncommitted changes..."
        git stash push --include-untracked --message "auto-stash before rebase from $current_branch onto $target_branch"
        stashed=1
    else
        stashed=0
    fi

    # Pull the latest changes into the target branch
    if [[ $pull_branch = 1 ]]; then
        echo "Fetching latest changes from origin/$target_branch..."
        git fetch origin "$target_branch"
        echo "Pulling latest changes into $target_branch..."
        git checkout "$target_branch"
        git pull --ff-only origin "$target_branch"
        git checkout "$current_branch"
    else
        echo "\"--pull\" has not been specified. $target_branch won't be pulled"
    fi

    echo "Rebasing $current_branch onto $target_branch..."
    git rebase "$target_branch"

    if [[ $stashed = 1 ]]; then
        echo "Unstashing changes..."
        git stash pop
    fi

    echo "$current_branch has been rebased on $target_branch in $(pwd)"
}

# move the repository $1 onto the branch $2, detached when the global
# detach_checkout is 1
# a name that is not a branch (e.g. a tag or a sha) is checked out detached,
# as git does
checkout_branch_or_commit() {
    local repo="$1" branch="$2"
    if [[ $detach_checkout = 1 ]]; then
        echo "Checking out $repo to $branch (detached)..."
        git -C "$repo" checkout --detach "$branch"
    else
        echo "Checking out $repo to $branch..."
        git -C "$repo" checkout "$branch"
    fi
}

# checkout / pull the community, enterprise and upgrade repositories
# refuses to run when a repo has staged or unstaged changes
handle_branch_switch() {
    # default to "-c" value if not specified
    [[ "$checkout_community" = "" ]] && checkout_community="$checkout_branch"
    [[ "$checkout_enterprise" = "" ]] && checkout_enterprise="$checkout_branch"

    # define arrays for mapping of branches to directories
    dirs=("$community_dir" "$enterprise_dir" "$upgrade_dir")
    branches=("$checkout_community" "$checkout_enterprise" "$checkout_upgrade")
    pulls=("$pull_branch" "$pull_branch" "$pull_upgrade")

    # check for unstaged or staged changes in git repositories
    for i in "${!dirs[@]}"; do
        dir="${dirs[$i]}"
        branch="${branches[$i]}"
        should_pull="${pulls[$i]}"

        # no need to do anything for this dir
        if [[ $should_pull = 0 && "$branch" = "" ]]; then
            echo "No need to do git operations for $dir"
            continue
        fi

        # a detached HEAD has no upstream branch to pull from
        if [[ $detach_checkout = 1 && $should_pull = 1 && "$branch" != "" ]]; then
            print_error "\"--detach\" and \"--pull\" cannot be combined for $dir:
$branch would be checked out detached, so there is no branch to pull."
            exit 1
        fi

        cd "$dir" || exit 1
        if ! git diff --cached --quiet; then
            print_error "you cannot pull/checkout when there are staged changes in $dir."
            cd - >/dev/null
            exit 1
        fi
        if ! git diff --quiet; then
            print_error "you cannot pull/checkout when there are unstaged changes in $dir."
            cd - >/dev/null
            exit 1
        fi
        cd - >/dev/null
    done

    # Switch branches in both repositories
    for i in "${!dirs[@]}"; do
        dir="${dirs[$i]}"
        branch="${branches[$i]}"
        should_pull="${pulls[$i]}"

        cd "$dir" || exit 1
        if [[ $branch != "" ]]; then
            checkout_branch_or_commit "$dir" "$branch"
        fi
        if [[ $should_pull = 1 ]]; then
            current_branch="$(git rev-parse --abbrev-ref HEAD)"
            echo '"-p" has been specified.' "Pulling $dir ($current_branch) to latest changes..."
            git pull --ff-only origin "$current_branch"
        fi
        cd - >/dev/null
    done

    echo "Done git branch operations."
}
