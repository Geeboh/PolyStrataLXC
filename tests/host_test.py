"""Redirect hardware paths and mock all PVE programs. Run without root."""
import os,pathlib,subprocess,tempfile
P=pathlib.Path
with tempfile.TemporaryDirectory() as d:
    root=P(d)
    s=P('scripts/proxmox.sh').read_text()
    s=s.replace('$EUID == 0','1 == 1').replace('-c $node && -c /dev/kfd','1 == 1')
    s=s.replace('/sys/class/',d+'/sys/class/').replace('/var/lib/polystratalxc',d+'/state')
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
 printf '{"description":"PolyStrataLXC-%s%s\\\\n","hostname":"%s","unprivileged":%s,"features":"%s"}\\n' "$token" "$SUFFIX" "${HOST_TEST:-polystrata-777}" "${UNPRIV:-1}" "${FEATURES-nesting=1}"
 ;;
pveam) echo 'system ubuntu-24.04-standard_24.04-2_amd64.tar.zst' ;;
pct)
 case $1 in
 config) echo "description: PolyStrataLXC-$(cat "$SIM/state/777/token")"; echo 'unprivileged: 1' ;;
 status) echo "status: ${STATUS:-stopped}" ;;
 exec)
   case $4 in
   ip)
     if [[ $SLOW == yes ]] && (( $(grep -c 'exec 777 -- ip' "$SIM/log") <= 5 )); then exit 1; fi
     echo '2: eth0 inet 192.0.2.5/24 scope global eth0' ;;
   awk) cut -d' ' -f1,2 "$SIM/test.pub" ;;
   bash) [[ $BREAK != yes ]] || exit 1 ;;
   esac ;;
 esac ;;
esac
exit 0
""")
    mock.chmod(0o700)
    for cmd in 'pveversion pvesh pct pveam pvesm ip sleep'.split():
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
    created=run('create',BREAK='yes',FREE='335544320',SLOW='yes')
    assert created.returncode!=0 and 'attempt 6/60' in created.stdout, created
    archived=list((root/'state').glob('archive-777-*/receipt'))
    assert len(archived)==1 and (archived[0]/'token').read_text()=='obsolete'
    assert (old/'token').read_text()!='obsolete' and not (old/'apt-cache').exists()
    initial=(root/'log').read_text()
    assert '--features nesting=1' in initial and 'pct set' not in initial
    assert '192.0.2.99' not in initial
    starts=(root/'log').read_text().count('pct start')
    assert starts==1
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
