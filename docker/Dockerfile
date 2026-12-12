# Minimal TF2 dedicated server image: installed with steamcmd, all maps removed. Runs as user
# steam-docker (5000:5000), server in /srv/srcds, steamcmd in $STEAMCMD.
#
#   docker build docker -t tf2-srcds
#
# Download and pruning happen in one RUN (the download stage, prepare.sh), so neither the build
# cache nor the image ever holds the maps; the final stage copies only the pruned install.
ARG BASE=steamcmd/steamcmd:debian-trixie

FROM ${BASE} AS download
COPY prepare.sh /usr/local/bin/
ARG REQUIRED_VERSION=
RUN REQUIRED_VERSION="${REQUIRED_VERSION}" \
    bash /usr/local/bin/prepare.sh

# Only the downloaded version and build ID, as a file: the workflow builds this first (with
# --output type=local) and tags the image accordingly.
FROM scratch AS version
COPY --from=download /srv/srcds/.srcds-image /

# srcds loads the 32-bit libncurses/libtinfo 5, which Debian no longer packages.
FROM ${BASE} AS ncurses
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential ca-certificates gcc-multilib wget
WORKDIR /build
RUN wget -q https://ftp.gnu.org/pub/gnu/ncurses/ncurses-6.5.tar.gz \
 && echo "136d91bc269a9a5785e5f9e980bc76ab57428f604ce3e5a5a90cebc767971cc6  ncurses-6.5.tar.gz" | sha256sum -c - \
 && tar xf ncurses-6.5.tar.gz \
 && cd ncurses-6.5 \
 && CFLAGS="-m32" CXXFLAGS="-m32" LDFLAGS="-m32" \
      ./configure --host=i686-linux-gnu --prefix=/opt/ncurses --libdir=/opt/ncurses/lib \
        --with-shared --with-termlib --with-abi-version=5 \
 && make -j"$(nproc)" \
 && make install \
 && mkdir -p /output \
 && cp -L /opt/ncurses/lib/libncurses.so.5 /opt/ncurses/lib/libtinfo.so.5 /output/

FROM ${BASE}
ENV DEBIAN_FRONTEND=noninteractive
COPY --from=ncurses /output/ /usr/lib/i386-linux-gnu/
# The base already has libc6/libgcc-s1/libstdc++6 for both architectures (srcds_run is 32-bit,
# srcds_run_64 64-bit). Both builds' replay_srv.so need curl-gnutls. gdb is for -debug.
RUN apt-get update \
 && apt-get -y dist-upgrade \
 && apt-get install -y --no-install-recommends \
      adduser \
      ca-certificates \
      gdb \
      libcurl3t64-gnutls:amd64 \
      libcurl3t64-gnutls:i386 \
      zlib1g:amd64 \
      zlib1g:i386 \
 && rm -rf /var/lib/apt/lists/*

# The base's Steam files, for steam-docker. Its links are absolute into /root, which steam-docker
# can't read, so they are recreated: srcds finds steamclient.so through sdk32 and sdk64.
RUN adduser --uid 5000 --disabled-password --gecos "" steam-docker \
 && cd /home/steam-docker \
 && cp -r /root/.local .local \
 && mkdir .steam steamcmd \
 && steam=/home/steam-docker/.local/share/Steam \
 && ln -s "$steam" .steam/root \
 && ln -s "$steam" .steam/steam \
 && for bits in 32 64; do \
      ln -s "$steam/steamcmd/linux$bits" ".steam/sdk$bits" \
      && ln -sf steamclient.so "$steam/steamcmd/linux$bits/steamservice.so" || exit 1; \
    done \
 && ln -s /usr/bin/steamcmd steamcmd/steamcmd.sh \
 && mkdir -p /srv/srcds \
 && chown -R 5000:5000 /home/steam-docker /srv/srcds

COPY --from=download --chown=5000:5000 /srv/srcds /srv/srcds
# What the image is labelled (and tagged) as. The check makes sure that it's what it contains.
ARG VERSION=
ARG BUILD_ID=
RUN { [ -z "$VERSION" ] || grep -qx "VERSION=$VERSION" /srv/srcds/.srcds-image; } \
 && { [ -z "$BUILD_ID" ] || grep -qx "BUILD_ID=$BUILD_ID" /srv/srcds/.srcds-image; } \
 || { echo "!! not version $VERSION, build $BUILD_ID:"; cat /srv/srcds/.srcds-image; exit 1; } >&2

USER steam-docker
ENV USER=steam-docker HOME=/home/steam-docker
ENV STEAMCMD=$HOME/steamcmd

# The org.opencontainers.image.* labels are set by the workflow (docker/metadata-action).
LABEL steam.app_id="232250" \
      steam.required_version="${VERSION}" \
      steam.build_id="${BUILD_ID}" \
      srcds.game="tf2" \
      srcds.game_dir="tf"

WORKDIR /srv/srcds
# Arguments are appended. The image has no maps, so add one and pick it, e.g.:
#   docker run --rm -it -v /path/to/maps:/srv/srcds/tf/maps:ro tf2-srcds -norestart +map jump_example
# nice only takes effect with --cap-add=sys_nice --ulimit nice=40:40; otherwise it warns and goes on.
ENTRYPOINT ["/usr/bin/nice", "-n", "-20", "./srcds_run", "-game", "tf", "-debug"]
