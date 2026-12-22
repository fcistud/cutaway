"""Fails if anything that costs money, shows ads or tracks people finds its way into the app or the website.

Cutaway is free, with nothing to buy: no purchases, no subscriptions, no tips, no ads, no sponsored or affiliate links,
no analytics. GitHub runs this on every change, so it stays that way.
"""
import os, re, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
RULES = [
    (r'\bSKPayment|\bSKProduct|Product\.products\(|\.purchase\(|SubscriptionStoreView|StoreView\(|ProductView\(|Transaction\.updates', 'in-app purchases'),
    (r'GoogleMobileAds|\bGADMobileAds|\bGAD[A-Z]\w+View|import (AdSupport|AppTrackingTransparency|FBAudienceNetwork|UnityAds|AppLovinSDK)|ATTrackingManager|SKAdNetwork', 'ads'),
    (r'import (Firebase\w*|FBSDK\w*|Amplitude\w*|Mixpanel|Segment|Adjust\w*|AppsFlyer\w*|Sentry)|googletagmanager|google-analytics|gtag\(|plausible\.io|connect\.facebook\.net', 'tracking'),
    (r'[?&](tag|affid|aff_id|affiliate|aff|partner_id|ascsubtag|irclickid|clickid)=', 'affiliate links'),
    (r'buymeacoffee|ko-fi\.com|patreon\.com/(?!quaternius)|paypal\.me|github\.com/sponsors|donat(e|ion)s? (to|button|link)', 'asking for money'),
]
LOOK = [('ios', ('.swift', '.yml', '.plist')), ('docs', ('.html', '.js', '.css'))]
SKIP = ('/vendor/', '/build/', '.xcodeproj')

found = []
for top, kinds in LOOK:
    for folder, _, files in os.walk(os.path.join(ROOT, top)):
        for f in files:
            path = os.path.join(folder, f)
            if not f.endswith(kinds) or any(s in path for s in SKIP): continue
            text = open(path, encoding='utf-8', errors='ignore').read()
            for rx, what in RULES:
                for m in re.finditer(rx, text):
                    found.append(f'{os.path.relpath(path, ROOT)}:{text.count(chr(10), 0, m.start()) + 1}: {what}: {m.group(0)[:60]}')
if found:
    print('This would stop Cutaway being free all through:', *found, sep='\n  ')
    sys.exit(1)
print('Nothing to buy, no ads, no tracking, no affiliate links.')
