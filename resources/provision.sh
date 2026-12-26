#!/bin/sh

# Environment variables:
# OS_VERSION: the version of FreeBSD
# SECONDARY_USER: the username of the secondary user to create
# PKG_SITE_ARCHITECTURE: the name of the architecture used by the pkg site: http://pkg.freebsd.org
# FREYASHELL_GIT_TAG: a git tag for the freyashell version

set -exu

#ABI_VERSION="$(echo $OS_VERSION | cut -d . -f 1)"
#PACKAGE_SITE="https://pkg.FreeBSD.org/FreeBSD:$ABI_VERSION:$PKG_SITE_ARCHITECTURE/quarterly/Latest"
#IGNORE_OSVERSION=yes
ASSUME_ALWAYS_YES=yes

#export IGNORE_OSVERSION
export ASSUME_ALWAYS_YES

configure_boot_flags() {
  cat <<EOF >> /boot/loader.conf
autoboot_delay="-1"
console="comconsole"
EOF
}

configure_sendmail() {
  sysrc sendmail_enable=NO
  sysrc sendmail_submit_enable=NO
  sysrc sendmail_outbound_enable=NO
  sysrc sendmail_msp_queue_enable=NO
}

install_extra_packages() {
  cat /etc/pkg/FreeBSD.conf

  mv /etc/pkg/FreeBSD.conf /etc/pkg/FreeBSD_temp.conf
  sed '/${ABI}\//s/quarterly/latest/' /etc/pkg/FreeBSD_temp.conf > /etc/pkg/FreeBSD_temp1.conf
  sed '/^FreeBSD-base/,/^}/ s/enabled: no/enabled: yes/' /etc/pkg/FreeBSD_temp1.conf > /etc/pkg/FreeBSD.conf
  echo -n "quarterly -> latest"

  cat /etc/pkg/FreeBSD.conf
  
  freebsd-update  --not-running-from-cron fetch install

  pkg bootstrap -y
  
  sleep 1
  
  pkg update -f
  pkg upgrade 

  uname -a

  pkg install sudo bash curl rsync openssl git
}

configure_pre_login_message(){
# based on the https://jpmens.net/2019/12/18/ip-address-of-machine-on-console/
cat <<EOF > /etc/ifcfg.sh
#!/bin/sh

iface=vtnet0

#echo "********* \$(date) ******* BLA" > /tmp/ifcfg.banner

/sbin/ifconfig \$iface |
    awk 'BEGIN { getline ; IFACE = \$1; }
        /inet / { print "FREYA>IP4>" \$2;}
        /inet6/ {  if ( \$2 !~ /^fe80/ ) { print "FREYA>IP6>" \$2; } }'

rustc_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rustc -V | cut -w -f2")
rustcb_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rustc +beta --version" | cut -w -f2)
rustcn_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rustc +nightly --version" | cut -w -f2)
rusta_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rust-analyzer -V | cut -w -f2-")
rustab_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rust-analyzer +beta -V | cut -w -f2-")
rustan_v=\$(su $SECONDARY_USER -c "/home/$SECONDARY_USER/.cargo/bin/rust-analyzer +nightly -V | cut -w -f2-")
echo "FREYA>RUSTC>\${rustc_v}"
echo "FREYA>RUSTC>\${rustcb_v}"
echo "FREYA>RUSTC>\${rustcn_v}"
echo "FREYA>RUSTANALYZER>\${rusta_v}"
echo "FREYA>RUSTANALYZER>\${rustab_v}"
echo "FREYA>RUSTANALYZER>\${rustan_v}"
echo "FREYA>BOOTREADY"

EOF

chmod 744 /etc/ifcfg.sh

# FREYAREADY MESSAGE (report that boot has completed)
 # sed -i '' '/(%h) (%t)/s/\\r\\n\\r\\n/ FREYABOOTREADY\\r\\n\\r\\n/' /etc/gettytab

# Report the IP address i.e FREYA>IP4>10.0.2.15\nFREYA>IP6>...
  sed -i '' '/if=\/etc\/issue:/s/if=\/etc\/issue:/if=\/etc\/issue:\\\n\t:iM=\/etc\/ifcfg.sh:/' /etc/gettytab
}


configure_sudo() {
  mkdir -p /usr/local/etc/sudoers.d
  cat <<EOF > "/usr/local/etc/sudoers.d/$SECONDARY_USER"
Defaults:$SECONDARY_USER !requiretty
$SECONDARY_USER ALL=(ALL) NOPASSWD: ALL
EOF
  chmod 440 "/usr/local/etc/sudoers.d/$SECONDARY_USER"
}

setup_secondary_user() {
  pw useradd "$SECONDARY_USER" -m -s "$SHELL" -w none
}

setup_rust_rustup(){
  su $SECONDARY_USER -c "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y" -
  
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup toolchain install nightly"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup toolchain install beta"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup component add rust-analyzer"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup +beta component add rust-analyzer"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup +nightly component add rust-analyzer"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup +stable component add rust-src"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup +beta component add rust-src"
  su $SECONDARY_USER -c "PATH=\"\$HOME/.cargo/bin:\$PATH\" rustup +nightly component add rust-src"
}

configure_boot_scripts() {
  cat <<EOF > /usr/local/etc/rc.d/disks_prepare
#! /bin/sh

# PROVIDE: disks_prepare
# REQUIRE: FILESYSTEMS
# KEYWORD: 


. /etc/rc.subr

name="disks_prepare"
start_cmd="\${name}_start"
stop_cmd=":"

load_rc_config \$name
: \${disks_prepare_enable:=no}

RESOURCES_MOUNT_PATH='/mnt/resources'

mount_resources_disk() {
  # get the last disk
  disk="\$(sysctl -n kern.disks | grep -o 'vtbd1')"

  if [ -n "\$disk" ]; then
    disk="/dev/\$disk"
    #mkdir -p "\$RESOURCES_MOUNT_PATH"
    mount_msdosfs "\$disk" "\$RESOURCES_MOUNT_PATH"
  fi
}

install_authorized_keys() {
  echo "install_authorized_keys"
  if [ -s "\$RESOURCES_MOUNT_PATH/KEYS" ]; then
    echo "disk exists install_authorized_keys"
    mkdir -p "/home/$SECONDARY_USER/.ssh"
    cp "\$RESOURCES_MOUNT_PATH/KEYS" "/home/$SECONDARY_USER/.ssh/authorized_keys"
    chown "$SECONDARY_USER" "/home/$SECONDARY_USER/.ssh/authorized_keys"
    chmod 600 "/home/$SECONDARY_USER/.ssh/authorized_keys"
  fi
}

mount_freya_disk() {
  disk="\$(sysctl -n kern.disks | grep -o 'vtbd2')"

  if [ -n "\$disk" ]; then
    disk="/dev/\$disk"

    if ! gpart show \$disk | grep -q "freebsd-ufs"; then
      echo "re-creating \${disk} GPT and freebsd-ufs"
      gpart destroy -F \$disk
      gpart create -s GPT "\${disk}"
      gpart add -t freebsd-ufs -l storage "\${disk}"
    fi
    newfs -U -L storage "\${disk}p1"
    mount "\${disk}p1" "/home/$SECONDARY_USER/storage"

  # check if mount was successfull, if not try to destroy and create again
    if [ "$?" -ne 0 ]; then
      # try to destroy geom
      echo "mounting was not successfull! re-creating \${disk} GPT and freebsd-ufs"
      gpart destroy -F \$disk
      gpart create -s GPT "\${disk}"
      gpart add -t freebsd-ufs -l storage "\${disk}"
      newfs -U -L storage "\${disk}p1"
      mount "\${disk}p1" "/home/$SECONDARY_USER/storage"
    fi

    cp -r /home/$SECONDARY_USER/.cargo /home/$SECONDARY_USER/storage/.cargo
    chown -R "$SECONDARY_USER:$SECONDARY_USER" "/home/$SECONDARY_USER/storage"
  fi
}

format_swap() {
  disk="\$(sysctl -n kern.disks | grep -o 'vtbd3')"
  
  if [ -n "\$disk" ]; then
    disk="/dev/\$disk"

    if ! gpart show \$disk | grep -q "freebsd-swap"; then
      echo "re-creating \${disk} GPT and freebsd-swap"
      gpart destroy -F \$disk 
      gpart create -s GPT \$disk 
      gpart add -t freebsd-swap -l swap0 \$disk
    fi
  
    swapon \${disk}p1

  # check if mount was successfull, if not try to destroy and create again
    if [ "$?" -ne 0 ]; then
      echo "swapon failed on \${disk} re-creating GPT and freebsd-swap"
      gpart destroy -F \$disk 
      gpart create -s GPT \$disk 
      gpart add -t freebsd-swap -l swap0 \$disk
      swapon \${disk}p1
    fi
  fi
}

disks_prepare_start() 
{
	echo "Preparing disks"

    mount_resources_disk
    install_authorized_keys
    mount_freya_disk
    format_swap
}

load_rc_config \$name 
run_rc_command "\$1"

EOF

chmod 744 /usr/local/etc/rc.d/disks_prepare

echo 'disks_prepare_enable="YES"' >> /etc/rc.conf
}

setup_freya_home_directory() {
  local work_directory="/home/$SECONDARY_USER"
  local permissions="$SECONDARY_USER:$SECONDARY_USER"

  mkdir "$work_directory/storage"
  chown "$permissions" "$work_directory/storage"

  mkdir "$work_directory/.ssh"
  chown "$permissions" "$work_directory/.ssh"

  cat <<EOF >> $work_directory/env.toml
[[envs]]
key = "CARGO_HOME"
value = "/home/$SECONDARY_USER/storage/.cargo"

# if system supports RUSTUP, then a path to the rustup binary dir
# should be set. It uses the same path to access cargo and switch 
# between channels.
[[envs]]
key = "FREYA_RUSTUP_DIR_PATH"
value = "\${CARGO_HOME}/bin"

[[envs]]
key = "CARGO_INSTALL_ROOT"
value = "\${HOMEDIR}/.cargo"

[[envs]]
key = "PATH"
value = "\${HOMEDIR}/bin:/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin"

# a default toolchain name. A value is a full toolchain name
# channel-arch-hw-os-abi
[[envs]]
key = "FREYA_DEFAULT_TOOLCHAIN"
value = "stable-x86_64-unknown-freebsd"

# Syslog for the FREYA_SHELL
[[envs]]
key = "SYSLOG_LOGGER_DST_URI_FREYA_SHELL"
value = "local#"

[[envs]]
key = "SYSLOG_LOGGER_LOG_FACILITY_FREYA_SHELL"
value = "LOG_DAEMON"

[[envs]]
key = "SYSLOG_LOGGER_LOG_IDENTITY_FREYA_SHELL"
value = "freyashell"

EOF

  chown "$permissions" "$work_directory/env.toml"
}

setup_freyashell() {
  su $SECONDARY_USER -c "

  PATH=\"\$HOME/.cargo/bin:\$PATH\"
  
  cd /home/$SECONDARY_USER
  git clone --depth 1 --branch $FREYASHELL_GIT_TAG  https://codeberg.org/4neko/freya.git
  cd ./freya
  cargo build --bin freyashell --release
  "

  mkdir -p /usr/local/bin
  cp /home/$SECONDARY_USER/freya/target/release/freyashell /usr/local/bin/freyashell

  rm -rf /home/$SECONDARY_USER/freya

  # set the shell
  echo "/usr/local/bin/freyashell" >> /etc/shells

  # set freya user to work with freyashell
  chsh -s /usr/local/bin/freyashell $SECONDARY_USER
}

configure_tmpfs(){
  echo "varmfs=YES" >> /etc/rc.conf
  echo "varsize=400m" >> /etc/rc.conf
  echo "tmpfs=YES" >> /etc/rc.conf
  echo "tmpsize=256m" >> /etc/rc.conf
}

configure_fstab() {
  #cp /etc/fstab /tmp/fstab
  sed -i '' '/ufs\t/s/rw/ro/' /etc/fstab
  sed -i '' '/\/dev\/vtbd0p3/d' /etc/fstab
  echo -e "tmpfs\t/home/$SECONDARY_USER/.ssh\ttmpfs\trw,size=200m,mode=1777\t0\t0" >> /etc/fstab

  mkdir -p "/mnt/resources"
}

configure_hosts(){
  echo "configuring /etc/hosts"

  echo "10.0.2.2 freyacache" >> /etc/hosts
}

hardening_sysctl(){
 # if needed
}

configure_boot_flags
configure_sendmail
install_extra_packages
setup_secondary_user
configure_pre_login_message
configure_sudo
setup_rust_rustup
configure_boot_scripts
setup_freya_home_directory
setup_freyashell
configure_tmpfs
configure_fstab
configure_hosts
hardening_sysctl
