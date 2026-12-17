"""Redirect hardware paths and mock all PVE programs. Run without root."""
import os,pathlib,subprocess,tempfile
P=pathlib.Path
with tempfile.TemporaryDirectory() as d:
    root=P(d)
    s=P('scripts/proxmox.sh').read_text()
    s=s.replace('$EUID == 0','1 == 1').replace('-c $node && -c /dev/kfd','1 == 1')
    s=s.replace('/sys/class/',d+'/sys/class/').replace('/var/lib/polystratalxc',d+'/state')
    s=s.replace('/etc/systemd/network',d+'/network')
    (root/'host').write_text(s)
    gpu=root/'sys/class/drm/renderD128/device'
    gpu.mkdir(parents=True)
    (gpu/'vendor').write_text('0x1002')
    (gpu/'driver').symlink_to('amdgpu')
    (gpu/'mem_info_vram_total').write_text('8589934592')
    (root/'sys/class/net/vmbr0/bridge').mkdir(parents=True)
    mock=root/'mock'
    mock.write_text("""#!/bin/bash
echo "$0 $*" >> "$SIM/log"
case ${0##*/} in
 ip)
   if [[ $1 == link && $2 == set ]]; then touch "$SIM/up"; fi ;;
 systemctl)
   if [[ $1 == is-active && $3 == NetworkManager ]]; then exit 3; fi ;;
 networkctl)
   if [[ $1 == reconfigure && -f $SIM/up ]]; then touch "$SIM/renew"; fi ;;
 ifquery) exit 1 ;;
pvesm) echo "fast zfspool active 400000000 100 ${FREE:-399999900}" ;;
pvesh)
 if [[ $2 == /cluster/nextid ]]; then
   [[ $BUSY != yes ]] || exit 1
   if [[ $RACE == yes ]]; then
     [[ ! -e $SIM/checked ]] || exit 1
     touch "$SIM/checked"
   fi
   echo 777; exit
 fi
 [[ $2 == /nodes/*/lxc/777/config && $3 == --output-format && $4 == json ]] || exit 2
 token=$(cat "$SIM/state/777/token")
 printf '{"description":"PolyStrataLXC-%s%s\\\\n","hostname":"%s","unprivileged":%s,"features":"%s","net0":"name=eth0,ip=%s"}\\n' "$token" "$SUFFIX" "${HOST_TEST:-polystrata-777}" "${UNPRIV:-1}" "${FEATURES-nesting=1}" "${METHOD:-dhcp}"
 ;;
pveam) echo 'system ubuntu-24.04-standard_24.04-2_amd64.tar.zst' ;;
pct)
 case $1 in
 config) echo "description: PolyStrataLXC-$(cat "$SIM/state/777/token")"; echo 'unprivileged: 1' ;;
 create)
   [[ $(umask) == 0022 && "$*" == *"--start 1"* ]] || exit 8
   touch "$SIM/running" ;;
 status)
   mode=stopped
   if [[ -e $SIM/running ]]; then mode=running; fi
   echo "status: ${STATUS:-$mode}" ;;
 exec)
   case $4 in
   ip)
     if [[ $DOWN == yes && ! -f $SIM/renew ]]; then exit 0; fi
     if [[ $NOLEASE == yes ]]; then echo '2: eth0 inet 169.254.1.2/16 scope global eth0'; exit 0; fi
     if [[ $SLOW == yes ]] && (( $(grep -c 'exec 777 -- ip' "$SIM/log") <= 5 )); then exit 1; fi
     echo '2: eth0 inet 192.0.2.5/24 scope global eth0' ;;
   awk) cut -d' ' -f1,2 "$SIM/test.pub" ;;
   bash)
     if [[ $6 == *"ip link set dev eth0 up"* ]]; then
       bash -c "$6" || exit 1
     elif [[ $BREAK == yes ]]; then exit 1; fi ;;
   esac ;;
 esac ;;
esac
exit 0
""")
    mock.chmod(0o700)
    for cmd in 'pveversion pvesh pct pveam pvesm ip sleep networkctl systemctl ifquery'.split():
        (root/cmd).symlink_to(mock)
    subprocess.run(['ssh-keygen','-q','-t','ed25519','-N','','-f',d+'/test'],check=True)
    def run(mode,**kw):
        env=dict(PATH=d+':/usr/bin:/bin',SIM=d,STORAGE='fast',CTID='777',RENDER='/dev/dri/renderD128',**kw)
        return subprocess.run(['bash',d+'/host',mode],env=env,text=True,capture_output=True,
                              input=(root/'test.pub').read_text()+'777\n',timeout=10)
    plan=run('plan')
    assert plan.returncode==0 and '96 GiB RAM | 320 GiB disk' in plan.stdout
    for mode in ('plan','create'):
        low=run(mode,FREE='335544319')
        assert low.returncode!=0 and 'at least 320 GiB' in low.stderr
    assert run('plan',FREE='335544320').returncode==0
    assert run('create',BUSY='yes').returncode!=0
    assert run('create',APT_CACHER_NG='192.0.2.20:70000').returncode!=0
    assert 'pct create' not in (root/'log').read_text()
    old=root/'state/777'
    old.mkdir(parents=True,exist_ok=True)
    (old/'token').write_text('obsolete')
    (old/'apt-cache').write_text('192.0.2.99')
    for blocked in [dict(BUSY='yes'),dict(RACE='yes')]:
        assert run('create',**blocked).returncode!=0
        assert (old/'token').read_text()=='obsolete'
    created=run('create',BREAK='yes',FREE='335544320',SLOW='yes',DOWN='yes')
    assert created.returncode!=0 and 'attempt 6/60' in created.stdout, created
    assert (root/'renew').exists(), created
    fallback=root/'network/zz-polystratalxc-eth0.network'
    assert 'DHCP=ipv4' in fallback.read_text()
    fallback.unlink()
    profile=root/'network/eth0.network'
    profile.write_text('[Match]\nName=eth0\n[Network]\nDHCP=ipv4\n')
    archived=list((root/'state').glob('archive-777-*/receipt'))
    assert len(archived)==1 and (archived[0]/'token').read_text()=='obsolete'
    assert (old/'token').read_text()!='obsolete' and not (old/'apt-cache').exists()
    initial=(root/'log').read_text()
    assert '--features nesting=1' in initial and 'pct set' not in initial
    assert '192.0.2.99' not in initial
    starts=(root/'log').read_text().count('pct start')
    assert starts==0 and '--ostype ubuntu --features nesting=1 --start 1' in initial
    assert (old/'token').stat().st_mode & 0o077 == 0
    assert (old/'key').stat().st_mode & 0o077 == 0
    (root/'running').unlink()
    for bad in (dict(SUFFIX='oops'),dict(UNPRIV='0'),dict(HOST_TEST='wrong')):
        assert run('resume',**bad).returncode!=0
    assert (root/'log').read_text().count('pct start')==starts
    before=(root/'log').read_text()
    assert run('nesting',SUFFIX='wrong',FEATURES='').returncode!=0
    fixed=run('nesting',STATUS='running',FEATURES='keyctl=1,nesting=0,fuse=1')
    assert fixed.returncode==0 and 'Restart CT' in fixed.stdout
    changes=(root/'log').read_text()[len(before):]
    assert changes.count('pct set 777 --features keyctl=1,fuse=1,nesting=1')==1
    assert 'pct exec' not in changes and 'pct reboot' not in changes and 'pct stop' not in changes
    r=run('resume',FREE='100',APT_CACHER_NG='192.0.2.20',FEATURES='')
    assert 'pct set 777 --features nesting=1' in (root/'log').read_text()
    assert r.returncode==0 and 'bash psx pair 192.0.2.5 ssh-ed25519' in r.stdout,(r.stdout,r.stderr)
    log=(root/'log').read_text()
    assert log.index('http://192.0.2.20:3142/') < log.rindex('apt-get -o')
    assert run('resume').returncode==0
    assert (root/'log').read_text().count('http://192.0.2.20:3142/')==2
    assert run('resume',APT_CACHER_NG='off').returncode==0
    assert 'rm -f /etc/apt/apt.conf.d/90polystratalxc-cache' in (root/'log').read_text()
    fragment=s.split("  run bash -ec '",1)[1].split("' _ ",1)[0]
    fragment=fragment.replace('/etc/apt/apt.conf.d/90polystratalxc-cache',d+'/apt.conf')
    apt=subprocess.run(['bash','-ec',fragment,'_','http://192.0.2.20:3142/'],
                       env=dict(os.environ,APT_CONFIG=d+'/apt.conf'),capture_output=True,text=True,check=True)
    assert "HTTP='http://192.0.2.20:3142/'" in apt.stdout and "HTTPS='DIRECT'" in apt.stdout
    assert log.count('pct create')==1 and '--timezone Australia/Hobart' in log
    assert '--unprivileged 1' in log and 'pct destroy' not in log
    assert '--cores 16 --memory 98304 --swap 0 --rootfs fast:320' in log

    # A working guest bypasses recovery. An unconfigured one reuses PVE's profile.
    assert (root/'log').read_text().count('/networkctl reconfigure eth0')==1
    (root/'renew').unlink()
    (root/'up').unlink()
    recovered=run('resume',DOWN='yes')
    assert recovered.returncode==0 and (root/'renew').exists(), recovered
    assert not fallback.exists() and 'DHCP=ipv4' in profile.read_text()
    before=(root/'log').read_text()
    blocked=run('resume',METHOD='manual',NOLEASE='yes')
    assert blocked.returncode!=0 and 'No guest network settings changed' in blocked.stderr
    assert '/networkctl reconfigure' not in (root/'log').read_text()[len(before):]
    failed=run('resume',NOLEASE='yes')
    assert failed.returncode!=0 and 'network diagnostics' in failed.stdout
    trace=(root/'log').read_text()[len(before):]
    assert 'journalctl' in trace and 'apt-get' not in trace and 'pct push' not in trace

    # Run the guest locale fragment against a temporary locale.gen and fake tools.
    section=s[s.index('export DEBIAN_FRONTEND='):s.index('apt-get install -y tzdata')]
    assert section.index('LC_ALL=C.UTF-8') < section.index('apt-get -o')
    assert section.index('install -y locales') < section.index('locale-gen')
    gen=root/'locale.gen'
    gen.write_text('# en_AU.UTF-8 UTF-8\nen_US.UTF-8 UTF-8\nfr_FR.UTF-8 UTF-8\n')
    section=section.replace('/etc/locale.gen',str(gen))
    shell="""
apt-get(){ test "$LC_ALL" = C.UTF-8; }
locale-gen(){ :; }
locale(){ echo "$CHARMAP"; }
update-locale(){ test "$1" = LANG=en_AU.UTF-8; }
"""
    for encoding in ('UTF-8','UTF-8','ANSI_X3.4-1968'):
        check=subprocess.run(['bash','-ec',shell+section],capture_output=True,
                             env=dict(os.environ,CHARMAP=encoding))
        assert (check.returncode==0)==(encoding=='UTF-8')
    for loc in ('en_AU','en_US','fr_FR'):
        assert gen.read_text().splitlines().count(loc+'.UTF-8 UTF-8')==1
