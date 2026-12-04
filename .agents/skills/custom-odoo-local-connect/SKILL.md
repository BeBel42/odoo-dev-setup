---
name: custom-local-connect
description: Use this skill when trying to connect to a local Odoo instance
---

# Connecting to a local Odoo instance

## Overview

This Odoo project is organized as a set of worktrees: one worktree per branch name. This layout lets you run several Odoo instances side by side.

## Connecting over HTTP

Each Odoo instance sits behind a reverse proxy that routes requests by hostname:

| Hostname                                 | Destination                                                                  |
|------------------------------------------|------------------------------------------------------------------------------|
| `http://<workspace_name>.localhost:8080` | The instance belonging to the workspace named `<workspace_name>`             |
| `http://localhost:8080`                  | An index page listing every available Odoo instance, with a link to each one |

If a workspace name is too long, it may be truncated. In that case a hash is appended to the end of the name — a constraint imposed by Docker.
Don't hesitate to check the index page to find the correct url for the current workspace.

## Connecting to the PostgreSQL database

Each workspace has its own PostgreSQL database, so that instances stay isolated from one another. Use the workspace's Docker Compose file to locate the workspace's database container.

## Login and password

Demo user, with limited privileges (Marc Demo):

| Field    | Value  |
|----------|--------|
| username | `demo` |
| password | `demo` |

Admin user, with the most privileges (Mitchell Admin) — use this one by default:

| Field    | Value   |
|----------|---------|
| username | `admin` |
| password | `admin` |

## Troubleshooting

- The browser tools run firefox-developer-edition under the hood. If you have trouble logging in to the instance, ask the user to connect to it first, so that your later requests reach Odoo directly instead of landing on the login screen.
