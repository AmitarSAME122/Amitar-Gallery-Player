# Third-party notices

AmitarGalleryPlayer is an MIT-licensed application source. It uses third-party packages whose licenses remain independent of the application license.

The dependency set includes Flutter and Dart SDK components, media_kit/libmpv, photo_manager, file_picker, pro_image_editor, ffmpeg_kit_flutter_new_full, material_ui, image, flutter_svg, hive_ce, shared_preferences and supporting Dart packages.

Before redistributing platform binaries, review the license files and notices shipped by the exact resolved package versions, their transitive native libraries and the codec configuration used for that build. FFmpeg and libmpv license obligations depend on the actual build configuration; this file does not grant rights to codecs or libraries beyond the upstream licenses.

Keep dependency notices and upstream license files with distributed binaries where required. Do not remove third-party copyright or license notices.


## FFmpegKit Full native media bundle

The application currently depends on `ffmpeg_kit_flutter_new_full` `^3.0.0` for native-only media export. The Full flavor is selected intentionally instead of the GPL flavor. The Flutter plugin package declares LGPL-3.0; the bundled FFmpeg 8.1.3 build includes a broad non-GPL library set (for example OpenH264, Kvazaar, libaom, libvpx, Opus and LAME) but does not include GPL-only integrations such as x264, x265 or xvidcore. This statement describes the selected package flavor, not patent rights or redistribution rights for every codec, media file or third-party binary.

For every release artifact, retain the exact license and copyright notices shipped with the resolved Flutter plugin and its native per-platform libraries. Review the actual resolved package archive/AAR/framework/Windows or Linux distribution for each target before redistribution; do not replace upstream notices with this summary. The source application's MIT license does not relicense any native dependency.
