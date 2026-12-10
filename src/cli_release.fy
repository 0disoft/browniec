module cli_release;

// Mirror of fairy.toml, checked by release_identity.
pub fn ref u8[] version(){return b"0.53.0";}

// Archive tools read these JSON literals from the selected source revision.
pub fn ref u8[] windows_runtimes(){return b"[{\"os\":\"Windows 11 Pro\",\"build\":\"26300\",\"environment\":\"native\"}]";}
pub fn ref u8[] linux_runtimes(){return b"[{\"os\":\"Debian 13.8\",\"kernel\":\"6.12.121+deb13-cloud-amd64\",\"glibc\":\"2.41\",\"page_bytes\":4096,\"filesystem\":\"ext4\",\"environment\":\"QEMU/KVM\"},{\"os\":\"Ubuntu 26.04.1\",\"kernel\":\"6.18.58.1-microsoft-standard-WSL2\",\"glibc\":\"2.43\",\"page_bytes\":4096,\"filesystem\":\"ext4\",\"environment\":\"WSL2\"}]";}

pub fn ref u8[] commands(){return b"[\"--help\",\"--version\",\"catalog-diff\",\"catalog-hash\",\"check\",\"check-session\",\"console\",\"eval-i32\",\"eval-i64\",\"host-fixture\",\"inspect\",\"run\",\"test-i32\",\"test-i64\",\"test-project\"]";}
