#!/usr/bin/env python3
"""Run on agentic with the OMP user's environment. Never prints API keys."""
import argparse, hashlib, json, os, pathlib, re, secrets, subprocess, tempfile
import urllib.request, urllib.parse, urllib.error
import yaml
P = pathlib.Path
NAME = 'polystrata-lxc'
def check(ok, msg):
    if not ok:
        raise SystemExit(msg)

def merged(old, provider):
    data = yaml.safe_load(old) or {}
    check(isinstance(data,dict), 'Expected YAML mapping')
    providers = data.get('providers',{})
    check(isinstance(providers,dict) and NAME not in providers, 'Existing provider or unsupported providers layout')
    if 'providers' in data:
        root = yaml.compose(old)
        nodes = [v for k,v in root.value if k.value == 'providers']
        check(len(nodes)==1 and isinstance(nodes[0],yaml.MappingNode) and not nodes[0].flow_style,
              'Expected one block-style providers mapping')
        i = nodes[0].start_mark
        pos = i.index-i.column
        block = yaml.safe_dump({NAME:provider},sort_keys=False)
        new = old[:pos]+''.join(' '*i.column+s for s in block.splitlines(True))+old[pos:]
    else:
        new = old.rstrip()+'\n'+yaml.safe_dump({'providers':{NAME:provider}},sort_keys=False)
    expected = dict(data,providers={**providers,NAME:provider})
    check(yaml.safe_load(new)==expected, 'Unexpected YAML change')
    return new

def write(path, text):
    fd,name=tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd,'w') as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.replace(name,path)
    finally:
        P(name).unlink(missing_ok=True)

def digest(data):
    return hashlib.sha256(data.encode()).hexdigest()

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args):
        return None

def main():
    os.umask(0o077)
    ap=argparse.ArgumentParser()
    ap.add_argument('action', choices=['connect','remove'])
    ap.add_argument('--url')
    ap.add_argument('--model')
    ap.add_argument('--context',type=int,default=8192)
    args=ap.parse_args()
    home=P.home()/'.omp/agent'
    path=home/'models.yml'
    state=home/'backups/polystratalxc'
    check(home.is_dir() and not path.is_symlink(),'Check OMP home and models.yml path')
    state.mkdir(mode=0o700,parents=True,exist_ok=True)
    record=state/'active.json'
    exists=path.exists()
    old=path.read_bytes().decode() if exists else ''
    if args.action=='remove':
        check(record.is_file(),'No managed connection')
        meta=json.loads(record.read_text())
        check(digest(old)==meta['after'],'File changed. Remove only the polystrata-lxc entry manually.')
        if meta['existed']:
            write(path,(state/meta['backup']).read_bytes().decode())
        else:
            path.unlink()
        record.unlink()
        return
    check(not record.exists(),'Already managed. Inspect current connection before replacing.')
    check(args.url and args.model and re.fullmatch('[A-Za-z0-9_./:+-]+',args.model),'Set --url and exact --model')
    url=urllib.parse.urlsplit(args.url)
    check(url.scheme=='https' and url.hostname and not url.username and not url.password and
          url.path=='/v1' and not url.query and not url.fragment,'Use a trusted HTTPS origin ending in /v1')
    check(args.context in (8192,16384,32768),'Use a verified context of 8192, 16384 or 32768')
    key=os.getenv('POLYSTRATA_API_KEY')
    check(key,'Export POLYSTRATA_API_KEY from local secret storage')
    client=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
    def call(endpoint,body=None,auth=True):
        headers={'Content-Type':'application/json'}
        if auth:
            headers['Authorization']='Bearer '+key
        req=urllib.request.Request(args.url+endpoint,None if body is None else json.dumps(body).encode(),headers)
        with client.open(req, timeout=180) as r:
            return json.load(r)
    try:
        call('/models',auth=False)
    except urllib.error.HTTPError as e:
        check(e.code in (401,403),'Unexpected unauthenticated response')
    else:
        raise SystemExit('Endpoint allows anonymous requests')
    check(args.model in [m['id'] for m in call('/models')['data']],'Unknown model ID')
    prompt='Reply with exactly PSX_OK'
    body={'model':args.model,'messages':[{'role':'user','content':prompt}],'max_tokens':256,'temperature':0}
    check('PSX_OK' in call('/chat/completions',body)['choices'][0]['message']['content'],'Chat failed')
    provider=dict(baseUrl=args.url,api='openai-completions',apiKey='POLYSTRATA_API_KEY',authHeader=True,
                  models=[dict(id=args.model,name='Qwen4 via PolyStrataLXC',contextWindow=args.context,maxTokens=2048)])
    new=merged(old,provider)
    backup=secrets.token_hex(8)+'.yml'
    write(state/backup,old)
    check(path.exists()==exists and (not exists or path.read_bytes()==old.encode()),'Config changed during probe')
    write(record,json.dumps(dict(after=digest(new),existed=exists,backup=backup)))
    write(path,new)
    target=NAME+'/'+args.model
    try:
        with tempfile.TemporaryDirectory() as scratch:
            result=subprocess.run(['omp','--model',target,'--no-tools','--no-session','-p',prompt],
                                  cwd=scratch,capture_output=True,text=True,timeout=240,check=True)
        check('PSX_OK' in result.stdout,'Unexpected OMP result')
    except BaseException:
        if path.exists() and digest(path.read_bytes().decode())==digest(new):
            if exists:
                write(path,old)
            else:
                path.unlink()
            record.unlink()
        raise
    print('OMP smoke returned PSX_OK. Confirm matching server request and model:',target)
if __name__=='__main__':
    main()
