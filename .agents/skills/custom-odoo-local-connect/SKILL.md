---
name: custom-local-connect
description: Use this skill when trying to connect to a local Odoo instance
---

# Connecting to a local Odoo instance

## Overview

This Odoo project is composed of worktrees: one worktree per branch name. This arrangement makes it possible to run multiple Odoo instances at the same time.

## Connecting through HTTP

Every Odoo instance sits behind a reverse proxy, which redirects requests based on the hostname:

| Hostname | Destination |
| --- | --- |
| `http://<truncated_workspace_name>-<hash>.localhost` | The instance of the workspace named `<workspace_name>` |
| `http://localhost` | An index page listing all the available Odoo instances, with their respective links |

To respect Docker's hostname limitations, the workspace name may be truncated, and a hash is always appended to ensure hostname uniqueness.

## Connecting to the PostgreSQL database

Each workspace has its own PostgreSQL database, so that each instance is isolated. Use the workspace's docker compose to find the workspace's database container.

## Login and password

Demo user, with little privileges (Marc Demo):

| Field | Value |
| --- | --- |
| username | `demo` |
| password | `demo` |

Admin user, with most privileges (Mitchell Admin) — use this one by default:

| Field | Value |
| --- | --- |
| username | `admin` |
| password | `admin` |

## Troubleshooting

- The browser tools use firefox-developer-edition under the hood. So if you have a problem logging in to the instance, ask the user to connect to it first, so that your future requests can connect to Odoo without ending up on the logging screen.
