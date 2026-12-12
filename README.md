# tf2-srcds

Minimal Team Fortress 2 dedicated server images (Linux, no maps: bring your own), built from Steam with
`docker/` and published to `ghcr.io/<owner>/tf2-srcds` by `.github/workflows/image.yml`.

The workflow runs every 3 hours (at :17 UTC) or on demand (`workflow_dispatch`, with `force` to rebuild), and
builds only when Steam requires a newer version than `latest` has, or serves another build of the
server. Steam can announce a version before it serves the files; a run then waits up to 30 minutes for
them, and otherwise leaves it to the next run. The version tag is always the version that was downloaded.

| Tag | Image |
|---|---|
| `latest` | current TF2 version |
| `<version>` | that TF2 version; only the current and the previous one are kept |
| `<YYYYMMDD-HHMMSS>` | when that image was built (UTC) |

After a build on the default branch with new server files, or a forced one, it starts the
[tempus-srcds](https://github.com/tempusxyz/tempus-srcds) image build, which builds on `latest`. That
uses a GitHub App installed on tempus-srcds with Actions read and write, whose ID and private key are
the secrets `TEMPUS_SRCDS_TRIGGER_APP_ID` and `TEMPUS_SRCDS_TRIGGER_APP_KEY`.

Run manually on another branch, it always builds, and each tag gets a `-<branch>` suffix
(`latest-my-branch`, with characters that tags don't allow replaced by `-`). Two versions are kept
per branch.

It runs as `steam-docker` (5000:5000), the server is in `/srv/srcds`,
and arguments are appended to `nice -n -20 ./srcds_run -game tf -debug`. Don't mount a volume over
`/srv/srcds` itself, as that hides the server; mount only maps, addons, configs etc. inside it.

    docker run --rm -it --cap-add=sys_nice --ulimit nice=40:40 \
      -v /path/to/maps:/srv/srcds/tf/custom/my_maps/maps:ro \
      ghcr.io/<owner>/tf2-srcds:latest -norestart -nobreakpad +map jump_example

For the 64-bit server, override the entrypoint:

    docker run --rm -it ... --entrypoint ./srcds_run_64 \
      ghcr.io/<owner>/tf2-srcds:latest -game tf -norestart -nobreakpad +map jump_example

To build locally: `docker build docker -t tf2-srcds`
