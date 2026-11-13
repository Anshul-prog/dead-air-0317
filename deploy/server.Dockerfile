# DEAD AIR: 03:17 - dedicated game server image.
# Build context = repository root, AFTER exporting the "Linux Server" preset:
#   godot --headless --path . --export-release "Linux Server" build/linux_server/deadair_server.x86_64
#   docker build -f deploy/server.Dockerfile -t deadair-server:latest .
# Secrets are supplied at run time (DEADAIR_TICKET_SECRET, DEADAIR_SERVER_API_KEY); none are baked in.
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libfontconfig1 \
    && rm -rf /var/lib/apt/lists/* && useradd --create-home --uid 10001 deadair
WORKDIR /srv/deadair
COPY --chown=deadair:deadair build/linux_server/deadair_server.x86_64 build/linux_server/deadair_server.pck ./
RUN chmod +x deadair_server.x86_64
USER deadair
EXPOSE 24500/udp
ENTRYPOINT ["./deadair_server.x86_64", "--headless", "--"]
CMD ["--server", "--port=24500"]
