# syntax=docker/dockerfile:1
FROM docker:29-cli AS docker-cli
FROM python:3.12-slim-trixie AS python

FROM jenkins/jenkins:2.580.3-lts-jdk21
USER root
COPY --from=python /usr/local/ /usr/local/
COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker-cli /usr/local/libexec/docker/cli-plugins/ /usr/local/libexec/docker/cli-plugins/
RUN ldconfig && python -m pip install --no-cache-dir ansible-core==2.19.8

USER jenkins
COPY plugins.lock /usr/share/jenkins/ref/plugins.lock
ARG JENKINS_PLUGIN_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/jenkins/plugins
RUN <<'INSTALL_PLUGINS'
set -eu
mkdir -p /usr/share/jenkins/ref/plugins
cd /usr/share/jenkins/ref/plugins
export JENKINS_PLUGIN_MIRROR
grep -Ev '^#|^[[:space:]]*$' ../plugins.lock | xargs -P 6 -n 3 sh -ec '
    plugin=$1
    version=$2
    checksum=$3
    curl --fail --silent --show-error --location --connect-timeout 10 --max-time 75 \
        --retry 3 --retry-all-errors --output "$plugin.jpi" \
        "$JENKINS_PLUGIN_MIRROR/$plugin/$version/$plugin.hpi"
    printf "%s  %s.jpi\n" "$checksum" "$plugin" | sha256sum --check
' install-plugin
INSTALL_PLUGINS
