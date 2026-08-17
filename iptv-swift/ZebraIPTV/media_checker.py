#!/usr/bin/env python3
"""
Media Metadata Checker
Checks MP4/MKV URLs for multiple quality options, subtitles, and audio tracks
Uses only ffmpeg (no ffprobe)
"""

import sys
import subprocess


def install_dependencies():
    """Install required Python packages and check for ffmpeg"""
    print("=" * 80)
    print("CHECKING DEPENDENCIES")
    print("=" * 80)
    
    # Check and install Python packages
    required_packages = ['requests']
    
    for package in required_packages:
        try:
            __import__(package)
            print(f"✅ {package} is already installed")
        except ImportError:
            print(f"📦 Installing {package}...")
            try:
                subprocess.check_call([sys.executable, '-m', 'pip', 'install', package])
                print(f"✅ {package} installed successfully")
            except subprocess.CalledProcessError:
                print(f"❌ Failed to install {package}")
                print(f"   Please install manually: pip install {package}")
                return False
    
    # Check for ffmpeg in common paths
    print("\n🔍 Checking for ffmpeg...")
    
    possible_paths = [
        'ffmpeg',
        '/usr/local/bin/ffmpeg',
        '/opt/homebrew/bin/ffmpeg',
        '/usr/bin/ffmpeg',
    ]
    
    ffmpeg_found = False
    for path in possible_paths:
        try:
            result = subprocess.run([path, '-version'], capture_output=True, timeout=5)
            if result.returncode == 0:
                print(f"✅ ffmpeg is installed at: {path}")
                ffmpeg_found = True
                break
        except (FileNotFoundError, subprocess.TimeoutExpired):
            continue
    
    if not ffmpeg_found:
        print("❌ ffmpeg not found!")
        print("\n⚠️  ffmpeg is required for this script to work.")
        print("   Install it using: brew install ffmpeg")
        response = input("\nDo you want to continue anyway? (y/n): ").strip().lower()
        if response != 'y':
            return False
    
    print("=" * 80)
    print()
    return True


# Install dependencies before importing
if not install_dependencies():
    print("\n❌ Dependency check failed. Exiting...")
    sys.exit(1)


import requests
import re
from typing import List, Optional
from dataclasses import dataclass


@dataclass
class MediaMetadata:
    url: str
    has_multiple_qualities: bool
    has_multiple_subtitles: bool
    has_multiple_audio: bool
    qualities_found: List[str]
    subtitles_found: List[str]
    audio_tracks_found: List[str]
    error: Optional[str] = None
    
    @property
    def passes_all_checks(self) -> bool:
        return (self.has_multiple_qualities and
                self.has_multiple_subtitles and
                self.has_multiple_audio)


class MediaMetadataChecker:
    def __init__(self, timeout: int = 30):
        self.timeout = timeout
        self.session = requests.Session()
        self.session.headers.update({
            'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36'
        })
        self.ffmpeg_path = None
        self.has_ffmpeg = self._check_ffmpeg()
    
    def _check_ffmpeg(self) -> bool:
        """Check if ffmpeg is available"""
        possible_paths = [
            'ffmpeg',
            '/usr/local/bin/ffmpeg',
            '/opt/homebrew/bin/ffmpeg',
            '/usr/bin/ffmpeg',
        ]
        
        for ffmpeg_path in possible_paths:
            try:
                result = subprocess.run(
                    [ffmpeg_path, '-version'],
                    capture_output=True,
                    timeout=5
                )
                if result.returncode == 0:
                    self.ffmpeg_path = ffmpeg_path
                    return True
            except (FileNotFoundError, subprocess.TimeoutExpired):
                continue
        
        return False
    
    def check_url(self, url: str) -> MediaMetadata:
        """Check a single URL for media metadata"""
        try:
            url_lower = url.lower()
            
            # Only check MP4 and MKV files
            if '.mp4' in url_lower or '.mkv' in url_lower:
                return self._check_video_file(url)
            else:
                return MediaMetadata(
                    url=url,
                    has_multiple_qualities=False,
                    has_multiple_subtitles=False,
                    has_multiple_audio=False,
                    qualities_found=[],
                    subtitles_found=[],
                    audio_tracks_found=[],
                    error="Only MP4 and MKV files are supported"
                )
            
        except Exception as e:
            return MediaMetadata(
                url=url,
                has_multiple_qualities=False,
                has_multiple_subtitles=False,
                has_multiple_audio=False,
                qualities_found=[],
                subtitles_found=[],
                audio_tracks_found=[],
                error=f"Unexpected error: {str(e)}"
            )
    
    def _check_video_file(self, url: str) -> MediaMetadata:
        """Check direct video file using ffmpeg"""
        if not self.has_ffmpeg:
            return MediaMetadata(
                url=url,
                has_multiple_qualities=False,
                has_multiple_subtitles=False,
                has_multiple_audio=False,
                qualities_found=[],
                subtitles_found=[],
                audio_tracks_found=[],
                error="ffmpeg not available - install it: brew install ffmpeg"
            )
        
        try:
            # Run ffmpeg to get stream info
            cmd = [
                self.ffmpeg_path,
                '-i', url,
                '-hide_banner'
            ]
            
            result = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=self.timeout
            )
            
            # ffmpeg outputs info to stderr
            output = result.stderr
            
            if not output:
                return MediaMetadata(
                    url=url,
                    has_multiple_qualities=False,
                    has_multiple_subtitles=False,
                    has_multiple_audio=False,
                    qualities_found=[],
                    subtitles_found=[],
                    audio_tracks_found=[],
                    error="No data returned from URL"
                )
            
            # Parse ffmpeg output
            qualities = set()
            subtitles = []
            audio_tracks = []
            video_streams = []
            
            lines = output.split('\n')
            
            for line in lines:
                line = line.strip()
                
                # Parse video streams
                if 'Stream #' in line and 'Video:' in line:
                    resolution_match = re.search(r'(\d{3,4})x(\d{3,4})', line)
                    codec_match = re.search(r'Video:\s*([^,\s]+)', line)
                    
                    if resolution_match:
                        width, height = resolution_match.groups()
                        resolution = f"{width}x{height}"
                        video_info = resolution
                        
                        if codec_match:
                            codec = codec_match.group(1)
                            video_info += f" ({codec})"
                        
                        video_streams.append(video_info)
                        qualities.add(resolution)
                
                # Parse audio streams
                elif 'Stream #' in line and 'Audio:' in line:
                    lang_match = re.search(r'\(([a-z]{2,3})\)', line)
                    codec_match = re.search(r'Audio:\s*([^,\s]+)', line)
                    channels_match = re.search(r'(mono|stereo|5\.1|7\.1|\d+\.\d+ channels?)', line, re.IGNORECASE)
                    
                    track_info = []
                    
                    if lang_match:
                        track_info.append(lang_match.group(1))
                    
                    if codec_match:
                        track_info.append(codec_match.group(1))
                    
                    if channels_match:
                        track_info.append(channels_match.group(1))
                    
                    if track_info:
                        audio_tracks.append(' - '.join(track_info))
                    else:
                        audio_tracks.append(f"track_{len(audio_tracks) + 1}")
                
                # Parse subtitle streams
                elif 'Stream #' in line and 'Subtitle:' in line:
                    lang_match = re.search(r'\(([a-z]{2,3})\)', line)
                    codec_match = re.search(r'Subtitle:\s*([^,\s]+)', line)
                    
                    subtitle_info_parts = []
                    
                    if lang_match:
                        subtitle_info_parts.append(lang_match.group(1))
                    
                    if codec_match:
                        subtitle_info_parts.append(f"[{codec_match.group(1)}]")
                    
                    if subtitle_info_parts:
                        subtitles.append(' - '.join(subtitle_info_parts))
                    else:
                        subtitles.append(f"subtitle_{len(subtitles) + 1}")
            
            return MediaMetadata(
                url=url,
                has_multiple_qualities=len(qualities) > 1,
                has_multiple_subtitles=len(subtitles) > 1,
                has_multiple_audio=len(audio_tracks) > 1,
                qualities_found=video_streams if video_streams else sorted(list(qualities)),
                subtitles_found=subtitles,
                audio_tracks_found=audio_tracks
            )
            
        except subprocess.TimeoutExpired:
            return MediaMetadata(
                url=url,
                has_multiple_qualities=False,
                has_multiple_subtitles=False,
                has_multiple_audio=False,
                qualities_found=[],
                subtitles_found=[],
                audio_tracks_found=[],
                error="Timeout while analyzing video file"
            )
        except Exception as e:
            return MediaMetadata(
                url=url,
                has_multiple_qualities=False,
                has_multiple_subtitles=False,
                has_multiple_audio=False,
                qualities_found=[],
                subtitles_found=[],
                audio_tracks_found=[],
                error=f"Error: {str(e)}"
            )
    
    def check_urls(self, urls: List[str], max_workers: int = 5) -> List[MediaMetadata]:
        """Check multiple URLs sequentially with detailed progress"""
        results = []
        total = len(urls)
        
        print(f"⏳ Starting analysis of {total} URL(s)...\n")
        
        for i, url in enumerate(urls, 1):
            print(f"[{i}/{total}] Analyzing: {url}")
            print("-" * 80)
            
            try:
                result = self.check_url(url)
                results.append(result)
                
                if result.error:
                    print(f"❌ ERROR: {result.error}")
                else:
                    # Print detailed findings
                    print(f"📊 Audio Tracks: {len(result.audio_tracks_found)}")
                    if result.audio_tracks_found:
                        for idx, audio in enumerate(result.audio_tracks_found, 1):
                            print(f"   {idx}. {audio}")
                    
                    print(f"📝 Subtitles: {len(result.subtitles_found)}")
                    if result.subtitles_found:
                        for idx, sub in enumerate(result.subtitles_found, 1):
                            print(f"   {idx}. {sub}")
                    
                    print(f"🎬 Qualities: {len(result.qualities_found)}")
                    if result.qualities_found:
                        for idx, qual in enumerate(result.qualities_found, 1):
                            print(f"   {idx}. {qual}")
                    
                    # Overall status
                    print()
                    if result.passes_all_checks:
                        print("✅ PASSES ALL CHECKS (Multiple audio + subtitles + qualities)")
                    else:
                        checks = []
                        if result.has_multiple_audio:
                            checks.append("✅ audio")
                        else:
                            checks.append("❌ audio")
                        
                        if result.has_multiple_subtitles:
                            checks.append("✅ subtitles")
                        else:
                            checks.append("❌ subtitles")
                        
                        if result.has_multiple_qualities:
                            checks.append("✅ qualities")
                        else:
                            checks.append("❌ qualities")
                        
                        print(f"⚠️  Status: {' | '.join(checks)}")
                
                print()
                    
            except Exception as e:
                print(f"❌ FAILED: {str(e)}")
                print()
        
        return results


def print_results(results: List[MediaMetadata]):
    """Pretty print the results"""
    print("\n" + "="*80)
    print("MEDIA METADATA CHECK RESULTS")
    print("="*80 + "\n")
    
    all_checks_passed = []
    two_checks_passed = []
    one_or_less_checks_passed = []
    
    for i, result in enumerate(results, 1):
        if result.error:
            continue
        
        checks_passed = sum([
            result.has_multiple_qualities,
            result.has_multiple_subtitles,
            result.has_multiple_audio
        ])
        
        if checks_passed == 3:
            all_checks_passed.append((result.url, result))
        elif checks_passed == 2:
            missing = []
            if not result.has_multiple_qualities:
                missing.append("qualities")
            if not result.has_multiple_subtitles:
                missing.append("subtitles")
            if not result.has_multiple_audio:
                missing.append("audio")
            two_checks_passed.append((result.url, result, missing))
        else:
            one_or_less_checks_passed.append((result.url, checks_passed))
    
    # Summary
    print("="*80)
    print("SUMMARY")
    print("="*80)
    print(f"Total URLs checked: {len(results)}")
    print(f"✅ All checks passed (3/3): {len(all_checks_passed)}")
    print(f"⚠️  Two checks passed (2/3): {len(two_checks_passed)}")
    print(f"❌ One or less checks passed: {len(one_or_less_checks_passed)}")
    print("="*80)
    
    if all_checks_passed:
        print("\n🎉 URLs WITH ALL METADATA (Quality + Subtitles + Audio):")
        print("-" * 80)
        for url, result in all_checks_passed:
            print(f"✅ {url}")
            print(f"   • Qualities: {', '.join(result.qualities_found)}")
            print(f"   • Subtitles: {', '.join(result.subtitles_found)}")
            print(f"   • Audio: {', '.join(result.audio_tracks_found)}")
            print()
    
    if two_checks_passed:
        print("\n⚠️  URLs WITH TWO OUT OF THREE (Missing one type):")
        print("-" * 80)
        for url, result, missing in two_checks_passed:
            print(f"⚠️  {url}")
            print(f"   Missing: {', '.join(missing)}")
            if result.qualities_found:
                print(f"   • Qualities: {', '.join(result.qualities_found)}")
            if result.subtitles_found:
                print(f"   • Subtitles: {', '.join(result.subtitles_found)}")
            if result.audio_tracks_found:
                print(f"   • Audio: {', '.join(result.audio_tracks_found)}")
            print()
    
    if one_or_less_checks_passed:
        print("\n❌ URLs WITH ONE OR LESS METADATA TYPE:")
        print("-" * 80)
        for url, checks in one_or_less_checks_passed:
            print(f"❌ {url} ({checks}/3 checks passed)")
    
    print()


def load_urls_from_file(filename: str) -> List[str]:
    """Load URLs from a text file (one URL per line)"""
    urls = []
    skipped = []
    
    try:
        with open(filename, 'r') as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith('#'):
                    # Only accept .mp4 and .mkv URLs
                    if '.mp4' in line.lower() or '.mkv' in line.lower():
                        urls.append(line)
                    else:
                        skipped.append(line)
        
        if skipped:
            print(f"\n⚠️  Skipped {len(skipped)} non-MP4/MKV URLs:")
            for url in skipped[:5]:
                print(f"   - {url[:80]}{'...' if len(url) > 80 else ''}")
            if len(skipped) > 5:
                print(f"   ... and {len(skipped) - 5} more")
            print()
        
        return urls
    except FileNotFoundError:
        print(f"❌ File not found: {filename}")
        return []


def main():
    print("📹 Media Metadata Checker")
    print("=" * 80)
    print("Checking MP4 and MKV files for: Multiple qualities, subtitles, and audio tracks\n")
    
    file_path = input("Enter the path to your URLs file: ").strip()
    file_path = file_path.strip('"').strip("'")
    
    urls_to_check = load_urls_from_file(file_path)
    
    if not urls_to_check:
        print("\n❌ No valid MP4/MKV URLs found in the file!")
        print("\nMake sure your file contains MP4 or MKV URLs (one per line).")
        print("Lines starting with # are treated as comments and ignored.")
        print("\nSupported formats: .mp4, .mkv")
        return
    
    print(f"✅ Found {len(urls_to_check)} MP4/MKV URL(s) to analyze")
    
    checker = MediaMetadataChecker(timeout=30)
    
    if checker.has_ffmpeg:
        print(f"✅ Using ffmpeg at: {checker.ffmpeg_path}\n")
    
    results = checker.check_urls(urls_to_check, max_workers=5)
    print_results(results)


if __name__ == "__main__":
    main()

