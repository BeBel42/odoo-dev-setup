<?php
// lists the odoo instances currently attached to the proxy network, so the
// user can pick one; discovery is done through podman's docker-compatible api
// because instances come and go with the worktrees
const SOCKET = '/run/podman/podman.sock';
const NETWORK = 'odoo-proxy-network';

function api_get(string $path): array
{
    $sock = stream_socket_client('unix://' . SOCKET, $errno, $errstr, 5);
    if (!$sock) {
        return [];
    }
    fwrite($sock, "GET $path HTTP/1.0\r\nHost: localhost\r\n\r\n");
    $raw = stream_get_contents($sock);
    fclose($sock);

    $body = substr($raw, strpos($raw, "\r\n\r\n") + 4);
    return json_decode($body, true) ?: [];
}

/** @return string[] subdomains of the running odoo containers */
function instances(): array
{
    $filters = urlencode(json_encode(['network' => [NETWORK]]));
    $names = [];
    foreach (api_get("/containers/json?filters=$filters") as $container) {
        $labels = $container['Labels'] ?? [];
        if (($labels['com.docker.compose.service'] ?? '') !== 'odoo') {
            continue;
        }
        // the project is "<prefix>_<instance>", and ./o derives the subdomain
        // from that same instance name
        $project = $labels['com.docker.compose.project'] ?? '';
        if (str_contains($project, '_')) {
            $names[] = substr($project, strpos($project, '_') + 1);
        }
    }
    $names = array_unique($names);
    rsort($names);
    return $names;
}

$instances = instances();
// keep the port caddy is published on, so the links follow compose changes
$port = parse_url('//' . ($_SERVER['HTTP_HOST'] ?? 'localhost'), PHP_URL_PORT);
$suffix = '.localhost' . ($port ? ":$port" : '');
?>
<!DOCTYPE html>
<html lang="en">
  <head>
	<meta charset="utf-8">
	<title>odoo instances</title>
	<style>
	  :root {
		  color-scheme: light dark;
		  --bg: #fff;
		  --fg: #1a1a1a;
		  --muted: #666;
		  --link: #0b57d0;
	  }
	  @media (prefers-color-scheme: dark) {
		  :root {
			  --bg: #16181a;
			  --fg: #e6e6e6;
			  --muted: #9aa0a6;
			  --link: #8ab4f8;
		  }
	  }
	  body {
		  font-family: sans-serif;
		  margin: 3rem auto;
		  max-width: 40rem;
		  background: var(--bg);
		  color: var(--fg);
	  }
	  li { margin: .4rem 0; font-size: 1.2rem; }
	  a { color: var(--link); }
	  code { color: var(--muted); }
	  .actions { display: flex; gap: .5rem; margin: .3rem 0 .7rem; }
	  .actions a {
		  background: #a44586;
		  border-radius: .5rem;
		  padding: .3rem .6rem;
		  font-size: 1rem;
		  line-height: 1;
		  text-decoration: none;
	  }
	  .actions a:hover { background: #8c3a72; }
	</style>
  </head>
  <body>
	<h1>Running odoo instances</h1>
	  <?php if (!$instances): ?>
	<p>None. Start one with <code>./o</code> from a worktree.</p>
	  <?php else: ?>
	<ul>
	  <?php foreach ($instances as $name): ?>
	  <?php $subdomain = htmlspecialchars($name . $suffix); ?>
	  <li>
		<a href="//<?= $subdomain ?>/"><?= htmlspecialchars($name) ?></a>
		<div class="actions">
		  <a href="//<?= $subdomain ?>/web/database/manager"
			 title="Database manager">🗄️</a>
		  <a href="//<?= $subdomain ?>/web/tests?debug=assets"
			 title="Hoot tests">🦉</a>
		</div>
	  </li>
		<?php endforeach ?>
	</ul>
	  <?php endif ?>
  </body>
</html>
