variable "os_version" {
  type = string
  description = "The version of the operating system to download and install"
}

variable "architecture" {
  default = "amd64"
  type = string
  description = "The architecture of CPU to use when building"
}

variable "image_architecture" {
  default = "amd64"
  type = string
  description = "The name of the architecture used by the ISO image"
}

variable "qemu_architecture" {
  default = "x86_64"
  type = string
  description = "The name of the architecture in the QEMU binary"
}

variable "pkg_site_architecture" {
  type = string
  description = "The name of the architecture used by the pkg site: http://pkg.freebsd.org"
}

variable "machine_type" {
  default = "pc"
  type = string
  description = "The type of machine to use when building"
}

variable "cpu_type" {
  default = "qemu64"
  type = string
  description = "The type of CPU to use when building"
}

variable "memory" {
  default = 4096
  type = number
  description = "The amount of memory to use when building the VM in megabytes"
}

variable "cpus" {
  default = 2
  type = number
  description = "The number of cpus to use when building the VM"
}

variable "disk_size" {
  default = "12G"
  type = string
  description = "The size in bytes of the hard disk of the VM"
}

variable "net_device" {
  default = "virtio-net"
  type = string
  description = "The driver to use for the network interface"
}

variable "checksum" {
  type = string
  description = "The checksum for the virtual hard drive file"
}

variable "root_password" {
  default = "vagrant"
  type = string
  description = "The password for the root user"
}

variable "SECONDARY_USER" {
  default = "vagrant"
  type = string
  description = "The name for the secondary user"
}

variable "FREYASHELL_GIT_TAG" {
  default = "0.2-staging1"
  type = string
  description = "The tag of the freyashell"
}

variable "headless" {
  default = false
  description = "When this value is set to `true`, the machine will start without a console"
}

variable "use_default_display" {
  default = true
  type = bool
  description = "If true, do not pass a -display option to qemu, allowing it to choose the default"
}

variable "display" {
  default = "cocoa"
  description = "What QEMU -display option to use"
}

variable "accelerator" {
  default = "tcg"
  type = string
  description = "The accelerator type to use when running the VM"
}

variable "firmware" {
  type = string
  description = "The firmware file to be used by QEMU"
}

variable "readonly_boot_media" {
  default = true
  description = "If true, the boot media will be mounted as readonly"
}

locals {
  iso_target_extension = "iso"
  iso_target_path = "packer_cache"
  
  has_checksum_prefix = substr(var.checksum, 0, 7) == "sha256:"
  checksum = local.has_checksum_prefix ? var.checksum : "sha256:${var.checksum}"

  image_full_remote_path = "${var.os_version}/FreeBSD-${var.os_version}-RELEASE-${var.image_architecture}-dvd1.iso"
  vm_name = "freebsd-${var.os_version}-${var.architecture}.qcow2"
  iso_full_target_path = "${local.iso_target_path}/${sha1(local.checksum)}.${local.iso_target_extension}"
  readonly_boot_media = var.readonly_boot_media ? "on" : "off"
}

source "qemu" "qemu" {
  machine_type = "${var.machine_type}"
  cpus = var.cpus
  memory = var.memory
  net_device = var.net_device

  disk_compression = true
  disk_interface = "virtio"
  disk_size = var.disk_size
  format = "qcow2"

  headless = var.headless
  use_default_display = var.use_default_display
  display = var.display
  accelerator = "none" // we manually specify multiple accelerators below
  qemu_binary = "qemu-system-${var.qemu_architecture}"
  firmware = var.firmware

  boot_wait = "7s"

  boot_command = [
    "1<wait35s>",
    "s<wait10>",
    "mdmfs -s 100m md1 /tmp<enter><wait>",
    "dhclient -l /tmp/dhclient.leases -p /tmp/dhclient.pid vtnet0<enter><wait5>",
    "fetch -o /tmp/installerconfig http://{{.HTTPIP}}:{{.HTTPPort}}/resources/installerconfig<enter><wait>",
    "ROOT_PASSWORD=${var.root_password} ",
    "bsdinstall script /tmp/installerconfig && reboot<enter>"
  ]

  ssh_username = "root"
  ssh_password = var.root_password
  ssh_timeout = "10000s"

  qemuargs = [
    ["-cpu", var.cpu_type],
    ["-boot", "strict=off"],
    ["-monitor", "none"],
    ["-accel", "hvf"],
    ["-accel", "kvm"],
    ["-accel", "tcg"],
    ["-monitor", "none"],
    ["-vga", "std"],
    ["-device", "virtio-blk-pci,drive=drive0,bootindex=0"],
    ["-device", "virtio-blk-pci,drive=drive1,bootindex=1"],
    ["-drive", "if=none,file={{ .OutputDir }}/{{ .Name }},id=drive0,cache=writeback,discard=ignore,format=qcow2"],
    ["-drive", "if=none,file=${local.iso_full_target_path},id=drive1,media=disk,format=raw,readonly=${local.readonly_boot_media}"],
  ]

  iso_checksum = var.checksum
  iso_target_extension = local.iso_target_extension
  iso_target_path = local.iso_target_path
  iso_urls = [
    "https://ftp.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}",
    "https://archive.freebsd.org/old-releases/ISO-IMAGES/${local.image_full_remote_path}",
    "http://ftp4.se.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}",
    "http://ftp2.de.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}",
    "https://ftp.lv.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}",
    "http://ftp4.us.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}",
    "http://ftp.at.freebsd.org/pub/FreeBSD/releases/ISO-IMAGES/${local.image_full_remote_path}"
  ]

  http_directory = "."
  output_directory = "output"
  shutdown_command = "shutdown -p now"
  vm_name = local.vm_name
}

packer {
  required_plugins {
    qemu = {
      version = ">= 1.1.4"
      source = "github.com/hashicorp/qemu"
    }
  }
}

build {
  sources = ["qemu.qemu"]

  provisioner "shell" {
    script = "resources/provision.sh"
    execute_command = "chmod +x {{ .Path }}; env {{ .Vars }} {{ .Path }}"
    environment_vars = [
      "SECONDARY_USER=${var.SECONDARY_USER}",
      "FREYASHELL_GIT_TAG=${var.FREYASHELL_GIT_TAG}",
      "OS_VERSION=${var.os_version}",
      "PKG_SITE_ARCHITECTURE=${var.pkg_site_architecture}"
    ]
  }

  provisioner "shell" {
    script = "resources/custom.sh"
    execute_command = "chmod +x {{ .Path }}; env {{ .Vars }} {{ .Path }}"
    environment_vars = [
      "SECONDARY_USER=${var.SECONDARY_USER}",
      "FREYASHELL_GIT_TAG=${var.FREYASHELL_GIT_TAG}",
    ]
  }

  provisioner "shell" {
    script = "resources/cleanup.sh"
    execute_command = "chmod +x {{ .Path }}; env {{ .Vars }} {{ .Path }}"
  }
}
