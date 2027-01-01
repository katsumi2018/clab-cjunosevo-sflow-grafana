"""Optional offline stream shuffle. Stop evpn_test before editing its configuration."""
import csv,json,random,sys
from pathlib import Path
SEED = int(sys.argv[1]) if len(sys.argv)>1 else 20270101
LENGTH = 256
base=Path(__file__).resolve().parent
file=base/'config.json'
config=json.loads(file.read_text())
rng=random.Random(SEED)
src=list(range(1,11))
dst=list(range(11,21))
rng.shuffle(src)
rng.shuffle(dst)
rates=list(range(10,101,10))*2
rng.shuffle(rates)
streams=[]
rows=[]
for n in range(20):
    i=src[n%10]
    j=dst[(n%10+3*(n//10))%10]
    k=101+n%6
    vn=5000+(k-100)*100
    name=f'S{i:02}-D{j-10:02}-VNI-{vn}'
    rate=rates[n]
    streams.append({'name':name,'type':'ipv4','network-interface':'eth1',
      'network-ipv4-address':f'10.{k}.{i}.2','destination-ipv4-address':f'10.{k}.{j}.2',
      'bgp-evpn-rd':f'10.0.2.{j-9}:{vn}','bgp-evpn-prefix':f'10.{k}.{j}.0/24',
      'vxlan-source-address':f'10.0.1.{i+1}','rx-vni':vn,'length':LENGTH,'pps':rate,'autostart':False})
    rows.append([name,'eth1',f'10.0.1.{i+1}','eth2',f'10.0.2.{j-9}',vn,rate,LENGTH])
config['streams']=streams
file.write_text(json.dumps(config,indent=2)+'\n')
with (base/'streams.csv').open('w',newline='') as f:
    w=csv.writer(f)
    w.writerow(['name','tx_if','src_vtep','rx_if','dst_vtep','vni','pps','length'])
    w.writerows(rows)
print(f'Seed {SEED}, {len(rows)} streams, {sum(rates)} pps')
