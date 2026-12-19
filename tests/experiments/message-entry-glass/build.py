#!/usr/bin/env python3
"""Build the separate simulator reference app; does not install or launch it."""
import plistlib
import subprocess
from pathlib import Path

source = Path(__file__).resolve().parent
output = Path('/tmp/SidebarGlassLab.app')
output.mkdir(exist_ok=True)
(output / 'Info.plist').write_bytes((source / 'Info.plist').read_bytes())
sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
subprocess.run([
    'xcrun', 'clang', '-fobjc-arc', '-Wall', '-Werror', '-target', 'arm64-apple-ios27.0-simulator',
    '-isysroot', sdk, '-framework', 'UIKit', '-framework', 'Foundation',
    str(source / 'main.m'), '-o', str(output / 'SidebarGlassLab')
], check=True)
subprocess.run(['codesign', '--force', '--sign', '-', str(output)], check=True)
print(output)
