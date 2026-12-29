"""Windows release checks. All files, user tools and SQLite profiles are private copies."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--cli",type=Path,default=Path(os.environ.get('APLUS_PROJECT_BIN',ROOT / 'Dist/APlus Project/aplus-project.exe')))
parser.add_argument("--report",type=Path)
args = parser.parse_args()
bin_path = args.cli.resolve()
digest = lambda f: hashlib.sha256(f.read_bytes()).hexdigest()
report = {'sha256':{p.name:digest(p) for p in (bin_path,bin_path.with_name('APlus Project.dll'))}}

def command(*argv, agent=False, success=True):
    result = subprocess.run([bin_path,*map(str,argv)],env={**profile,'APLUS_PROJECT_AGENT':str(int(agent))},
                            capture_output=True,timeout=30)
    assert (result.returncode==0)==success,(argv,result.stdout[:400],result.stderr[:400])
    return json.loads(result.stdout if success else result.stderr)

def desk(action, file=None, home=None, **params):
    if file is not None:
        params['file']=str(file)
    env={**profile,'APLUS_PROJECT_HOME':str(home)} if home else profile
    req=json.dumps(dict(action=action,**params))+'\n'
    p=subprocess.run([bin_path,'--desktop'],input=req.encode(),capture_output=True,env=env,timeout=30)
    assert p.returncode==0,p.stderr[:400]
    result=json.loads(p.stdout)
    assert result.get('ok'),(action,result.get('error'))
    return result

with tempfile.TemporaryDirectory(prefix='aplus-update-') as folder:
    work=Path(folder)
    profile=dict(os.environ,HOME=folder,USERPROFILE=folder,APLUS_PROJECT_HOME=str(work/'profile'))
    caps=command('capabilities')
    report['cliVersion']=caps['version']
    expected=json.loads((ROOT.parent/'Shared/Capabilities.json').read_bytes())
    assert caps==expected, 'Windows CLI differs from the shared command contract'
    assert 'locate' in caps['commands']['projects'] and 'fields' in caps['commands']['schedule']
    assert caps['sync']['usesRememberedPeople'] and caps['sync']['reconnect'] and caps['replay']
    assert (bin_path.parent/'WinSparkle.dll').is_file()
    assert (bin_path.parent/'Licenses/winsparkle.txt').is_file()
    source=desk('softwareUpdate')
    assert source['current']==caps['version'] and source['index'].startswith('https://api.github.com/repos/cznbnbnb/APlus-Project/')
    files=['APlus-Project-99.0.0-win-x64.msi','APlus-Project-99.0.0-win-x64.xml']
    release=dict(tag_name='v99.0.0',draft=False,prerelease=False,body='## 本版更新\n- 演示更新\n## 安装\n仅安装说明',
                 assets=[dict(name=f,state='uploaded',size=512) for f in files])
    update=desk('softwareUpdate',releases=json.dumps([release]))['update']
    assert update['summary']=='• 演示更新'
    assert update['feed']=='https://github.com/cznbnbnb/APlus-Project/releases/download/v99.0.0/'+files[1]
    msi,feed=release['assets']
    for candidate in [
        dict(release,draft=True),dict(release,prerelease=True),dict(release,assets=[]),
        dict(release,assets=[msi]),dict(release,assets=[feed]),
        dict(release,assets=[dict(msi,size=0),feed]),
        dict(release,assets=[msi,dict(feed,state='new')]),
        dict(release,assets=[dict(a,name=a['name'].replace('win-x64','win-arm64')) for a in release['assets']])
    ]:
        skipped=desk('softwareUpdate',releases=json.dumps([candidate]))['update']
        assert 'feed' not in skipped and skipped['version']==caps['version'],skipped
    # A newer Mac-only release must not hide an available Windows upgrade.
    mac_only=dict(release,tag_name='v99.0.1',assets=[
        dict(msi,name='APlus-Project-99.0.1-app-macOS-arm64.zip'),dict(feed,name='APlus-Project-99.0.1-macOS-arm64.xml')])
    for releases in ([mac_only,release],[release,mac_only]):
        assert desk('softwareUpdate',releases=json.dumps(releases))['update']==update
    report['updateCatalog']='complete Windows releases only, independent of release order'
    # Windows TEMP can use an 8.3 alias. Creation, reopening and recovery must use one history.
    alias=work/'creation-history.aproj'
    command('init',alias,'--name','创建测试')
    full=alias.resolve(strict=True)
    assert command('history',full)['count']==1
    command('add',full,'--title','复测')
    assert command('history',alias)['count']==2
    alias.unlink()
    assert command('history',alias,'--version',1)['plan']['name']=='创建测试'
    print('Project identity before creation and after removal OK',flush=True)
    report['samples']=[]
    samples=sorted([*(ROOT.parent/'Examples').glob('*.aproj'),*(ROOT.parent/'Shared/Fixtures').glob('*.aproj')])
    for source in samples:
        src=work/source.name
        shutil.copyfile(source,src)
        target=work/('copy-'+source.name)
        info=desk('load',src)
        plan=json.loads(src.read_bytes())
        assert [t['id'] for t in plan['tasks']]==[t['id'] for t in info['tasks']]
        desk('save',target,plan=info['plan'])
        assert digest(src)==digest(source)
        assert json.loads(target.read_bytes())==plan,source
        report['samples'].append(dict(name=source.name,version=plan['version'],tasks=len(plan['tasks']),semanticRoundTrip=True))
    print('Desktop load and save',len(samples),'Mac sample files OK',flush=True)
    assert set(i['version'] for i in report['samples'])=={1,2,3,4,5}
    report['backup']={}
    for label,second in [('both_legacy','Headset.aproj'),('mixed_v1_and_v5','Fields.aproj')]:
        backup=work/label/'source'
        home=work/label/'target'
        drafts=backup/'Drafts'
        drafts.mkdir(parents=True)
        db=backup/'library.sqlite3'
        for name in ['Review.aproj',second]:
            current=drafts/name
            shutil.copyfile(work/name,current)
            desk('load',current,home=backup)
        con=sqlite3.connect(db)
        paths=con.execute('select id,path from projects').fetchall()
        for ident,path in paths:
            con.execute('UPDATE projects SET path=? WHERE id=?',('/Users/Test/Library/Application Support/APlus Project/Drafts/'+Path(path).name,ident))
        con.commit()
        con.close()
        before={f:digest(f) for f in backup.rglob('*') if f.is_file()}
        data=desk('backup',db,home=home)
        actual=sorted((home/'Drafts').glob('*.aproj'))
        data.update(originalsUnchanged=all(digest(f)==h for f,h in before.items()),projectsAfter=len(desk('home',home=home)['projects']),localDraftFiles=len(actual))
        assert data['count']==data['versions']==data['projectsAfter']==data['localDraftFiles']==2,data
        assert data['originalsUnchanged']
        assert sorted(json.loads(f.read_bytes())['version'] for f in actual)==sorted(json.loads(f.read_bytes())['version'] for f in drafts.glob('*.aproj'))
        report['backup'][label]=data
    print('Mixed backups and original digests OK',flush=True)
    project=work/'Review.aproj'
    command('update',project,6,'--duration',9)
    command('update',project,6,'--duration',8,agent=True)
    command('--agent','update',project,6,'--duration',7)
    revisions=sorted(desk('history',project)['versions'],key=lambda x:x['version'])
    report['history']=[{k:v[k] for k in ('version','summary','source')} for v in revisions]
    assert [v['source'].split(' ')[0] for v in revisions[-3:]]==['CLI','AI','AI']
    snap=desk('load',project)
    assert snap['notice']['seen']==0
    replay=desk('replay',project)
    assert replay['steps'][-1]['version']==revisions[-1]['version']
    desk('seen',project,number=replay['last'])
    assert desk('load',project).get('notice',{'seen':1})['seen']>0
    print('Agent history, unread changes and replay OK',flush=True)
    # Test only with a private home. Never install into the machine account.
    skill=work/'.agents/skills/aplus-project/SKILL.md'
    state=command('agent','status')
    assert Path(state['skill']).resolve()==skill.resolve(),state.keys()
    command('agent','install')
    assert digest(skill)==digest(bin_path.parent/'Skills/aplus-project/SKILL.md')
    stock=skill.read_bytes()
    assert '在 Windows 上用 APlus Project'.encode() in stock
    # The earliest Windows guide still mentioned Mac. Keep both historical inputs independent of today's guide.
    previous=(ROOT/'Tests/Fixtures/Agent-2.13.20.md').read_bytes()
    for old in (previous,previous.replace('在 Windows 上用 APlus Project'.encode(),'在 Mac 上用 APlus Project'.encode())):
        skill.write_bytes(old)
        command('agent','install')
        assert skill.read_bytes()==stock
    skill.write_text('local custom content',encoding='utf8')
    old=digest(skill)
    command('agent','install',success=False)
    assert digest(skill)==old
    report['agentCustomPreserved']=True
    print('Isolated Agent installation protects user edits OK',flush=True)
    if args.report:
        args.report.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
