# -*- coding: utf-8 -*-
"""
ThingsBoard 设备迁移：实验环境 → 云端

只迁移「设备定义 + access token 凭证」，不含遥测历史。

用法（先准备实验环境的 token：浏览器 F12 → 应用 → 本地存储 → jwt_token）：

  python tb_migrate.py --src-token eyJhbGciOi...

可选参数：
  --src       实验环境地址，默认 http://192.168.1.100
  --dst       云端地址，默认 https://tb.nlecloud.com
  --dst-user  云端账号，默认 user@example.com
  --dst-pass  云端密码，默认 n13800138001L
  --dry-run   只打印将要创建什么，不真正写入
"""
import argparse
import json
import sys

import requests

DEFAULT_SRC = 'http://192.168.1.100'
DEFAULT_DST = 'https://tb.nlecloud.com'
DEFAULT_USER = 'user@example.com'
DEFAULT_PASS = 'n13800138001L'


def die(msg):
    print('[错误] ' + msg)
    sys.exit(1)


def get_json(sess, url, headers, params=None):
    r = sess.get(url, headers=headers, params=params, timeout=20)
    if r.status_code != 200:
        die('%s -> HTTP %d %s' % (url, r.status_code, r.text[:200]))
    return r.json()


def post_json(sess, url, headers, body):
    r = sess.post(url, headers=headers, data=json.dumps(body), timeout=20)
    return r


def login(base, user, pwd):
    url = base.rstrip('/') + '/api/auth/login'
    r = requests.post(url, json={'username': user, 'password': pwd}, timeout=20)
    if r.status_code != 200:
        die('登录 %s 失败：HTTP %d %s' % (base, r.status_code, r.text[:200]))
    token = r.json().get('token')
    if not token:
        die('登录响应里没有 token')
    return token


def list_devices(sess, base, headers):
    """分页拉全部设备"""
    out = []
    page = 0
    while page < 50:
        url = base.rstrip('/') + '/api/tenant/devices'
        body = get_json(sess, url, headers, {'pageSize': 100, 'page': page})
        data = body.get('data') or []
        out.extend(data)
        if not body.get('hasNext') or not data:
            break
        page += 1
    return out


def list_profiles(sess, base, headers):
    url = base.rstrip('/') + '/api/deviceProfiles'
    body = get_json(sess, url, headers, {'pageSize': 100, 'page': 0})
    return body.get('data') or []


def device_token(sess, base, headers, device_id):
    """读设备的 access token（凭证）"""
    url = base.rstrip('/') + '/api/device/%s/credentials' % device_id
    try:
        body = get_json(sess, url, headers)
    except SystemExit:
        return ''
    return body.get('credentialsId') or ''


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--src', default=DEFAULT_SRC)
    ap.add_argument('--src-token', required=True, help='实验环境的 jwt_token')
    ap.add_argument('--dst', default=DEFAULT_DST)
    ap.add_argument('--dst-user', default=DEFAULT_USER)
    ap.add_argument('--dst-pass', default=DEFAULT_PASS)
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()

    src = args.src.rstrip('/')
    dst = args.dst.rstrip('/')
    src_h = {'X-Authorization': 'Bearer ' + args.src_token, 'Accept': 'application/json'}

    print('== 读取实验环境设备 %s ==' % src)
    s = requests.Session()
    devices = list_devices(s, src, src_h)
    print('共 %d 台' % len(devices))
    if not devices:
        die('实验环境没有读到设备，token 可能过期或不正确')

    print('== 登录云端 %s ==' % dst)
    token = login(dst, args.dst_user, args.dst_pass)
    dst_h = {'X-Authorization': 'Bearer ' + token, 'Accept': 'application/json',
             'Content-Type': 'application/json'}
    d = requests.Session()

    profiles = list_profiles(d, dst, dst_h)
    pmap = {p['name']: p['id']['id'] for p in profiles}
    fallback = None
    for p in profiles:
        if p['name'] == 'default':
            fallback = p['id']['id']
    if fallback is None and profiles:
        fallback = profiles[0]['id']['id']
    print('云端 profile：%s' % (', '.join(pmap.keys()) or '无'))
    if not profiles:
        die('云端一个 device profile 都没有，请先手动建一个 default')

    existing = {x['name'] for x in list_devices(d, dst, dst_h)}
    print('云端已有设备：%s' % (', '.join(sorted(existing)) or '无'))

    created = skipped = failed = cred_failed = 0
    for dev in devices:
        name = dev['name']
        if name in existing:
            print('  跳过（已存在）%s' % name)
            skipped += 1
            continue
        profile_name = dev.get('deviceProfileName') or 'default'
        profile_id = pmap.get(profile_name) or fallback
        body = {
            'name': name,
            'type': profile_name,
            'label': dev.get('label') or '',
            'deviceProfileId': {'entityType': 'DEVICE_PROFILE', 'id': profile_id},
            'additionalInfo': dev.get('additionalInfo') or {},
        }
        print('  创建 %-18s profile=%s' % (name, profile_name))
        if args.dry_run:
            created += 1
            continue
        r = post_json(d, dst + '/api/device', dst_h, body)
        if r.status_code not in (200, 201):
            print('    [失败] HTTP %d %s' % (r.status_code, r.text[:200]))
            failed += 1
            continue
        new_id = r.json()['id']['id']

        # 沿用小程序的 access token，保证网关不用改配置就能连云端
        tok = device_token(s, src, src_h, dev['id']['id'])
        if tok:
            # 设备创建时 TB 已自动生成凭证，更新时必须带上凭证 id 和 deviceId
            cur = d.get(dst + '/api/device/%s/credentials' % new_id, headers=dst_h, timeout=20)
            cred = {
                'deviceId': {'entityType': 'DEVICE', 'id': new_id},
                'credentialsType': 'ACCESS_TOKEN',
                'credentialsId': tok,
            }
            cur_id = cur.json().get('id', {}).get('id') if cur.status_code == 200 else None
            if cur_id:
                cred['id'] = {'id': cur_id}
            rc = post_json(d, dst + '/api/device/credentials', dst_h, cred)
            if rc.status_code not in (200, 201):
                print('    [凭证失败] HTTP %d %s' % (rc.status_code, rc.text[:150]))
                cred_failed += 1
        created += 1

    print('\n== 完成：新建 %d，跳过 %d，失败 %d，凭证失败 %d ==' % (created, skipped, failed, cred_failed))


if __name__ == '__main__':
    main()
