"""Select columns from the official generator output in the verified release."""
import sys

import yaml

with open(sys.argv[1]) as source:
    upstream = yaml.safe_load(source)['modules']
metrics = {m['name']: m for module in ('synology', 'hrSystem', 'if_mib', 'ucd_memory',
                                      'ucd_la_table', 'ucd_system_stats')
           for m in upstream[module]['metrics']}


def select(names: str) -> dict:
    selected = [metrics[name] for name in names.split()]
    walk, get = set(), []
    for metric in selected:
        if not metric.get('indexes'):
            get.append(metric['oid'] + '.0')
            continue
        walk.add(metric['oid'])
        for lookup in metric.get('lookups', []):
            if 'oid' in lookup:
                walk.add(lookup['oid'])
    return dict(get=get, walk=sorted(walk), metrics=selected, timeout='3s', retries=1)


for name in ('ifHCInOctets', 'ifHCOutOctets', 'ifInErrors', 'ifOutErrors',
             'ifInDiscards', 'ifOutDiscards'):
    # Keep ifIndex for interfaces with empty or duplicate names.
    metrics[name]['lookups'] = [l for l in metrics[name]['lookups'] if l['labelname'] == 'ifName']
for name in ('raidFreeSize', 'raidTotalSize'):
    metrics[name]['type'] = 'gauge'
metrics['hrSystemUptime'].update(scale=0.01, help='System uptime in seconds')
metrics['laLoadInt'].update(scale=0.01, help='Load average over 1, 5 or 15 minutes')

system = select('''systemStatus temperature powerStatus systemFanStatus cpuFanStatus modelName version
    serviceUsers hrSystemUptime laLoadInt memTotalReal memAvailReal memBuffer memCached
    memTotalSwap memAvailSwap ssCpuRawUser ssCpuRawNice ssCpuRawSystem ssCpuRawIdle ssCpuRawWait
    ssCpuRawInterrupt ssCpuRawSoftIRQ ifHCInOctets ifHCOutOctets ifInErrors ifOutErrors
    ifInDiscards ifOutDiscards''')
storage = select('''diskStatus diskTemperature raidStatus raidFreeSize raidTotalSize
    storageIONReadX storageIONWrittenX storageIOReads storageIOWrites storageIOLA
    spaceIONReadX spaceIONWrittenX spaceIOReads spaceIOWrites spaceIOLA''')

# DSM indexes SMART rows independently of the ATA attribute number.
raw = metrics['diskSMARTAttrRaw']
index = raw['indexes'][0]['labelname']
raw['lookups'] = [dict(labels=[index], labelname=name, oid=metrics[name]['oid'], type='DisplayString')
                  for name in ('diskSMARTInfoDevName', 'diskSMARTAttrName')]
raw['lookups'].append(dict(labels=[], labelname=index))
smart = select('diskSMARTAttrRaw')
smart['filters'] = [dict(oid=metrics['diskSMARTAttrId']['oid'], targets=smart['walk'].copy(),
                         values=['^(5|9|12|197|198|199)$'])]

yaml.safe_dump({'modules': dict(synology=system, synology_storage=storage, synology_smart=smart)},
               sys.stdout, sort_keys=False)
