# Timestamp fixo para builds reproduzíveis: estabiliza rpmdb (INSTALLTIME/INSTALLTID),
# compilação do bootc-kcm, caches e initramfs gerado pelo dracut.
# Pode ser sobrescrito com: podman build --build-arg SOURCE_DATE_EPOCH=...
ARG SOURCE_DATE_EPOCH=1764038400

# ====================================================================
# ESTÁGIO 1: Compilação Isolada do Módulo Bootc KCM (KDE System Settings)
# ====================================================================
FROM quay.io/fedora/fedora-bootc:45 AS kcm-builder

ARG SOURCE_DATE_EPOCH

RUN --mount=type=cache,dst=/var/cache/dnf \
    export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    dnf install --setopt=tsflags=nodocs -y \
        git cmake extra-cmake-modules gcc-c++ ninja-build gettext \
        qt6-qtbase-devel qt6-qtdeclarative-devel \
        kf6-kcoreaddons-devel kf6-ki18n-devel kf6-kcmutils-devel kf6-kauth-devel && \
    git clone --depth=1 https://github.com/RafaYuri/bootc-kcm.git /tmp/bootc-kcm && \
    cmake -B /tmp/bootc-kcm/build -S /tmp/bootc-kcm \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_TESTING=OFF && \
    cmake --build /tmp/bootc-kcm/build --parallel "$(nproc)" && \
    DESTDIR=/tmp/kcm-install cmake --install /tmp/bootc-kcm/build && \
    find /tmp/kcm-install -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

# ====================================================================
# ESTÁGIO 2: Construção do Sistema (Base Fedora 45)
# ====================================================================
FROM quay.io/fedora/fedora-bootc:45 AS final
ARG SOURCE_DATE_EPOCH
LABEL ostree.bootable="true"
LABEL containers.bootc="1"

# Instalando o KDE Desktop com otimização de cache para nuvem
RUN --mount=type=cache,dst=/var/cache/dnf \
    export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    dnf update -y && \
    dnf install --setopt=tsflags=nodocs -y @kde-desktop --exclude=kcharselect,plasma-discover-packagekit,krfb,kwrite,akonadi* && \
    dnf clean all

# Copia a pasta de listas de pacotes para dentro da imagem temporariamente
COPY pacotes/ /tmp/pacotes/

# Instala os pacotes a partir das listas .txt
RUN --mount=type=cache,dst=/var/cache/dnf \
    export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    grep -v '^#' /tmp/pacotes/packages_system.txt | tr '\n' ' ' | xargs dnf install --setopt=tsflags=nodocs -y && \
    grep -v '^#' /tmp/pacotes/packages_dev_cli.txt | tr '\n' ' ' | xargs dnf install --setopt=tsflags=nodocs -y && \
    grep -v '^#' /tmp/pacotes/packages_apps.txt | tr '\n' ' ' | xargs dnf install --setopt=tsflags=nodocs -y && \
    dnf remove -y PackageKit plasma-browser-integration firewall-config && \
    dnf clean all

# Configuração de compressão BTRFS com zstd
COPY config/01-args.toml /tmp/sysconfig/
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    mv -v /tmp/sysconfig/01-args.toml /usr/lib/bootc/kargs.d/01-args.toml && \
    touch -h -d "@${SOURCE_DATE_EPOCH}" /usr/lib/bootc/kargs.d/01-args.toml && \
    rm -rf /tmp/*

# Configuração de verificação de assinatura Cosign/Sigstore para atualizações do bootc
COPY cosign.pub /etc/pki/containers/fedora_rynux.pub
COPY config/containers/policy.json /etc/containers/policy.json
COPY config/containers/registries.d/fedora_rynux.yaml /etc/containers/registries.d/fedora_rynux.yaml

# Instalando repositórios RPM Fusion, codecs multimídia e removendo o repositório
RUN --mount=type=cache,dst=/var/cache/dnf \
    export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    touch -h -d "@${SOURCE_DATE_EPOCH}" \
        /etc/pki/containers/fedora_rynux.pub \
        /etc/containers/policy.json \
        /etc/containers/registries.d/fedora_rynux.yaml && \
    dnf install --setopt=tsflags=nodocs -y https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm \
    https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm && \
    dnf install --setopt=tsflags=nodocs -y --allowerasing gstreamer1-plugins-ugly gstreamer1-plugins-bad-freeworld ffmpeg libavcodec-freeworld pipewire-codec-aptx && \
    dnf remove -y rpmfusion-free-release rpmfusion-nonfree-release && \
    dnf clean all

# Geração do cache de fontes estático e preservação para o boot
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    if [ -d /usr/share/fonts ]; then find /usr/share/fonts -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +; fi && \
    fc-cache -f && \
    for dir in /usr/lib/fontconfig/cache /var/cache/fontconfig; do \
        if [ -d "$dir" ]; then find "$dir" -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +; fi; \
    done

# Virtualização ativada sob demanda por sockets
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    systemctl enable virtqemud.socket virtnetworkd.socket virtstoraged.socket 2>/dev/null || systemctl enable libvirtd.socket

# Configuração dos repositórios Flatpak (Flathub puro)
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    dnf remove -y fedora-flathub-remote && \
    mkdir -p /etc/flatpak/remotes.d/ && \
    curl --retry 3 -Lo /etc/flatpak/remotes.d/flathub.flatpakrepo https://dl.flathub.org/repo/flathub.flatpakrepo && \
    touch -h -d "@${SOURCE_DATE_EPOCH}" /etc/flatpak/remotes.d/flathub.flatpakrepo && \
    rm -f /usr/lib/systemd/system/flatpak-add-fedora-repos.service

# Abertura do firewall para KDE Connect
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    firewall-offline-cmd --add-service=kdeconnect && \
    if [ -d /etc/firewalld ]; then find /etc/firewalld -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +; fi

# Integração do módulo Bootc KCM (System Settings + KAuth + Notificações Daemonless e CLI)
COPY --from=kcm-builder /tmp/kcm-install/usr/ /usr/
COPY --from=kcm-builder /tmp/kcm-install/etc/ /etc/
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    systemctl --global enable bootc-reboot-notify.path

# Instalação dos módulos extras do kernel ANTES da geração do initramfs
RUN --mount=type=cache,dst=/var/cache/dnf \
    export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    kver="$(rpm -q kernel-core --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -n 1)" && \
    dnf install --setopt=tsflags=nodocs -y "kernel-modules-extra-${kver}" && \
    dnf clean all

# ====================================================================
# CONFIGURAÇÃO MODULAR VIA SHELL SCRIPTS (build_scripts/)
# ====================================================================
COPY branding/ /tmp/branding/
COPY setup/ /tmp/setup/
COPY build_scripts/ /tmp/build_scripts/

# 1. Identidade visual (Ícones, os-release, Plymouth BGRT e Fastfetch)
# 2. Oh My Bash, notificação de atualização no .bashrc e Homebrew nativos
# 3. Central TUI de Pós-Instalação (rynux-setup) e scripts em /usr/share/rynux/setup
# 4. Consolidação de usuários/grupos em /usr/lib/{passwd,group} e rebuild do initramfs
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    chmod +x /tmp/build_scripts/*.sh && \
    /tmp/build_scripts/10-branding.sh && \
    /tmp/build_scripts/20-shell-and-homebrew.sh && \
    /tmp/build_scripts/30-setup-tui.sh && \
    /tmp/build_scripts/40-sysusers-and-initramfs.sh && \
    rm -rf /tmp/build_scripts

# Garante daemon-reload caso o bootc-fstab-edit modifique /etc/fstab no boot
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    mkdir -p /usr/lib/systemd/system/bootc-fstab-edit.service.d && \
    printf '[Service]\nExecStartPost=/usr/bin/sh -c "[ /etc/fstab -nt /run/systemd/generator ] && /usr/bin/systemctl daemon-reload || true"\n' \
    > /usr/lib/systemd/system/bootc-fstab-edit.service.d/reload-daemon.conf && \
    touch -h -d "@${SOURCE_DATE_EPOCH}" /usr/lib/systemd/system/bootc-fstab-edit.service.d/reload-daemon.conf

# Isolamento de arquivos voláteis e árvores não-RPM em camadas próprias no rechunk (chunkah),
# limpeza de caches/histórico voláteis (aux-cache do ldconfig e libdnf5 WAL/SHM) e
# normalização final de mtimes em /etc, /usr e /var para estabilizar os headers tar do chunkah.
RUN export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" && \
    for p in \
        /usr/lib/sysimage/rpm-ostree-base-db \
        /etc/pki/ca-trust/extracted/java/cacerts \
        /usr/share/rpm-ostree/treefile.json \
        /usr/lib/bootupd/updates/EFI.json; do \
        if [ -e "$p" ] && [ ! -L "$p" ]; then \
            setfattr -n user.component -v "base-volatil" "$p" || exit 1; \
        fi; \
    done && \
    for p in \
        /etc/brlapi.key \
        /var/cache/ibus/bus/registry \
        /usr/lib64/vlc/plugins/plugins.dat \
        /etc/sgml; do \
        if [ -e "$p" ] && [ ! -L "$p" ]; then \
            setfattr -n user.component -v "volatile-caches" "$p" || exit 1; \
        fi; \
    done && \
    if [ -d /usr/share/homebrew ] && [ ! -L /usr/share/homebrew ]; then \
        setfattr -n user.component -v "homebrew" /usr/share/homebrew || exit 1; \
    fi && \
    if [ -d /usr/share/oh-my-bash ] && [ ! -L /usr/share/oh-my-bash ]; then \
        setfattr -n user.component -v "oh-my-bash" /usr/share/oh-my-bash || exit 1; \
    fi && \
    rm -f /var/cache/ldconfig/aux-cache /usr/lib/sysimage/libdnf5/transaction_history.sqlite* && \
    rm -rf /var/cache/dnf /var/lib/dnf /var/log/* /tmp/* /var/tmp/* && \
    find /etc /usr /var -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

# LINTING: Verifica integridade da imagem para bootc/OSTree
RUN bootc container lint
