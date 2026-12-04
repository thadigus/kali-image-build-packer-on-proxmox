packer {
  # renovate: datasource=github-releases depName=hashicorp/packer
  required_version = "= 1.16.3"
  required_plugins {
    proxmox = {
      # renovate: datasource=github-releases depName=hashicorp/packer-plugin-proxmox
      version = "= 1.2.4"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}

variable "proxmox_url" {
  type = string
}

variable "proxmox_node" {
  type = string
}

variable "proxmox_user" {
  type = string
}

variable "proxmox_apikey" {
  type      = string
  sensitive = true
}

variable "insecure_skip_tls_verify" {
  type    = bool
  default = true
}

variable "vm_id" {
  type    = number
  default = 997
}

variable "vm_name" {
  type    = string
  default = "kali-base-image"
}

variable "pool" {
  type    = string
  default = ""
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_tag" {
  type    = string
  default = ""
}

variable "storage_pool" {
  type    = string
  default = "local-lvm"
}

variable "iso_storage_pool" {
  type    = string
  default = "local"
}

variable "cores" {
  type    = number
  default = 2
}

variable "memory" {
  type    = number
  default = 4096
}

variable "disk_size" {
  type    = string
  default = "40G"
}

variable "ssh_user" {
  type    = string
  default = "packer"
}

variable "ssh_private_key_file" {
  type = string
}

variable "build_key" {
  type = string
}

variable "build_passwd_local" {
  type      = string
  sensitive = true
}

variable "http_ip" {
  type    = string
  default = ""
}

variable "http_port" {
  type    = number
  default = 0
}

locals {
  # renovate: datasource=custom.kali-releases depName=kali-linux-installer
  kali_version      = "2026.3"
  kali_iso_checksum = "sha256:db9cbed33edb45727d16911813c2434fcd1419585007884153be22a03b30ec2f"

  # Packer behind NAT (in a container) must hand the installer an address it can reach.
  http_ip = var.http_ip != "" ? var.http_ip : "{{ .HTTPIP }}"
  preseed = {
    "/preseed.cfg" = templatefile("${abspath(path.root)}/preseed.cfg", {
      ssh_user     = var.ssh_user
      build_key    = var.build_key
      build_passwd = var.build_passwd_local
    })
  }
}

source "proxmox-iso" "kali" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_user
  token                    = var.proxmox_apikey
  insecure_skip_tls_verify = var.insecure_skip_tls_verify
  node                     = var.proxmox_node
  # Proxmox downloads the ISO in one API task, which can outlast the plugin's 1-minute default.
  task_timeout = "30m"

  vm_id   = var.vm_id
  vm_name = var.vm_name
  pool    = var.pool
  os      = "l26"
  bios    = "ovmf"
  machine = "q35"
  efi_config {
    efi_storage_pool = var.storage_pool
    # Kali doesn't support Secure Boot: its installer won't boot with the Microsoft keys enrolled.
    pre_enrolled_keys = false
    efi_format        = "raw"
    efi_type          = "4m"
  }
  tpm_config {
    tpm_version      = "v2.0"
    tpm_storage_pool = var.storage_pool
  }
  qemu_agent      = true
  cpu_type        = "host"
  cores           = var.cores
  memory          = var.memory
  scsi_controller = "virtio-scsi-pci"
  disks {
    type         = "scsi"
    disk_size    = var.disk_size
    storage_pool = var.storage_pool
    format       = "raw"
  }
  network_adapters {
    bridge   = var.bridge
    vlan_tag = var.vlan_tag
    model    = "virtio"
  }
  cloud_init              = true
  cloud_init_storage_pool = var.storage_pool

  boot_iso {
    type = "scsi"
    iso_urls = [
      "https://cdimage.kali.org/kali-${local.kali_version}/kali-linux-${local.kali_version}-installer-amd64.iso",
      "https://old.kali.org/kali-images/kali-${local.kali_version}/kali-linux-${local.kali_version}-installer-amd64.iso",
    ]
    iso_checksum     = local.kali_iso_checksum
    iso_storage_pool = var.iso_storage_pool
    iso_download_pve = true
    unmount          = true
  }
  http_content  = local.preseed
  http_port_min = var.http_port != 0 ? var.http_port : 8000
  http_port_max = var.http_port != 0 ? var.http_port : 9000
  boot_command = [
    "<wait15s>",
    "<e><bs><down><down><down><down>",
    "<bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs><bs>",
    " auto=true url=http://${local.http_ip}:{{ .HTTPPort }}/preseed.cfg priority=critical",
    "<enter>",
    "<leftCtrlOn>x<leftCtrlOff>",
  ]

  communicator           = "ssh"
  ssh_username           = var.ssh_user
  ssh_private_key_file   = var.ssh_private_key_file
  ssh_timeout            = "30m"
  ssh_handshake_attempts = 100
}

build {
  sources = ["source.proxmox-iso.kali"]

  provisioner "shell" {
    execute_command = "sudo sh -eux '{{ .Path }}'"
    inline = [
      "cloud-init clean --logs --configs all",
      "truncate -s 0 /etc/machine-id",
      "rm -f /var/lib/dbus/machine-id",
      "usermod -G '' ${var.ssh_user}",
      "rm -f /etc/sudoers.d/packer-build ~${var.ssh_user}/.ssh/authorized_keys",
    ]
  }
}
