import concurrent.futures, json, os, pathlib, shlex, subprocess, time, uuid
root=pathlib.Path(__file__).resolve().parent
agent=root.parent/'.build/arm64/arm64-apple-macosx/release/MacPairAgent'
def run(args, **kw):
    p=subprocess.run(args, capture_output=True, text=True, timeout=kw.pop('timeout',30), **kw)
    if p.returncode: raise RuntimeError(f'{args[0]} failed: {p.stderr[-700:]}')
    return p.stdout
settings={}
for line in run(['/usr/bin/ssh','-G','m4-build']).splitlines():
    k,_,v=line.partition(' ')
    settings.setdefault(k,v)
identity=root/'temporary_pairing_key'
run(['/usr/bin/ssh-keygen','-t','ed25519','-N','','-C','macpair-validation-'+str(uuid.uuid4()),'-f',str(identity)])
pairing_public=identity.with_suffix('.pub').read_text().strip()
run(['/usr/bin/ssh','m4-build','umask 077; cat >> "$HOME/.ssh/authorized_keys"'],input='\n'+pairing_public+'\n')
remote='/tmp/macpair-product-validation-'+str(uuid.uuid4())
run(['/usr/bin/ssh','m4-build','mkdir -m 700 '+shlex.quote(remote)])
try:
    run(['/usr/bin/scp',str(agent),'m4-build:'+remote+'/MacPairAgent'])
    run(['/usr/bin/ssh','m4-build','chmod 700 '+shlex.quote(remote+'/MacPairAgent')])
    pub=run(['/usr/bin/ssh','m4-build','cat /etc/ssh/ssh_host_ed25519_key.pub']).strip()
    hosts=root/'fixture_known_hosts'; hosts.write_text(''.join(f'mp-fixture-{i} {pub}\n' for i in range(3)))
    os.chmod(hosts,0o600)
    config=root/'ssh_config'
    parts=[]
    for i in range(3):
        parts.append(f'''Host mp-fixture-{i}
  HostName {settings['hostname'] if i==0 else '127.0.0.1'}
  User {settings['user']}
  Port 22
  IdentityFile "{identity}"
  IdentitiesOnly yes
  StrictHostKeyChecking yes
  HostKeyAlias mp-fixture-{i}
  UserKnownHostsFile "{hosts}"
  BatchMode yes
  ForwardAgent no
  ConnectTimeout 5
'''+('  ProxyCommand /usr/bin/ssh -F '+shlex.quote(str(config))+" -o BatchMode=yes -W '[%h]:%p' mp-fixture-"+str(i-1)+'\n' if i else ''))
    config.write_text('\n'.join(parts));os.chmod(config,0o600)
    def sample(i):
        start=time.monotonic()
        data=json.loads(run(['/usr/bin/ssh','-F',str(config),'mp-fixture-'+str(i),shlex.quote(remote+'/MacPairAgent')]))
        return {'path_hops':i+1,'valid':data['version']==1 and data['cores']>0,'architecture':data['architecture'],'cores':data['cores'],'elapsed_seconds':round(time.monotonic()-start,3)}
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool: results=list(pool.map(sample,range(3)))
    # Negative case: change the expected identity while preserving strict checking.
    key=root/'wrong_host_key'
    run(['/usr/bin/ssh-keygen','-t','ed25519','-N','','-f',str(key)])
    wrong=(key.with_suffix('.pub')).read_text().strip()
    hosts.write_text(f'mp-fixture-0 {wrong}\n')
    failure=subprocess.run(['/usr/bin/ssh','-F',str(config),'mp-fixture-0','true'],capture_output=True,text=True,timeout=15)
    assert failure.returncode!=0 and ('HOST IDENTIFICATION' in failure.stderr or 'Host key verification failed' in failure.stderr)
    # A real remote compiler task using a unique, temporary job directory.
    jobid=str(uuid.uuid4()).upper()
    job='Library/Application Support/MacPair/Jobs/'+jobid
    body='''#!/bin/bash
set -eu
cd "$(dirname "$0")"
printf 'print("MacPair real remote build OK")\\n' > main.swift
/usr/bin/xcrun swiftc main.swift -o hello
./hello
'''
    local=root/'remote-build-fixture.sh';local.write_text(body)
    run(['/usr/bin/ssh','m4-build','mkdir -p "$HOME/'+job+'"'])
    try:
        run(['/usr/bin/scp',str(local),'m4-build:'+job+'/build.sh'])
        output=run(['/usr/bin/ssh','m4-build',shlex.quote(remote+'/MacPairAgent')+' --job "$HOME/'+job+'"'],timeout=90)
        assert 'MacPair real remote build OK' in output
        remote_build={'exit_status':0,'output':output.strip(),'kind':'swiftc hello world in unique task directory'}
    finally:
        run(['/usr/bin/ssh','m4-build','rm -rf "$HOME/'+job+'"'])
    report={'scope':'1 physical M4; 3 SSH paths (direct, one jump, two jumps via loopback), NOT 3 physical Macs','remote_native_telemetry':results,'changed_host_key_rejected':True,'remote_build':remote_build,'persistent_remote_changes':False}
    (root/'remote-results.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))
finally:
    run(['/usr/bin/ssh','m4-build','rm -rf '+shlex.quote(remote)])
    cleanup = 'import pathlib,sys; p=pathlib.Path.home()/".ssh/authorized_keys"; s=p.read_text(); p.write_text("\\n".join(x for x in s.split("\\n") if x != sys.argv[1]))'
    run(['/usr/bin/ssh','m4-build', 'python3 -c '+shlex.quote(cleanup)+' '+shlex.quote(pairing_public)])
    for filename in ['temporary_pairing_key','temporary_pairing_key.pub','wrong_host_key','wrong_host_key.pub','ssh_config','fixture_known_hosts']:
        (root/filename).unlink(missing_ok=True)
