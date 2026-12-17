This directory contains only the PCM signature generator and CRC32 helper from
[shazam_identifier 1.0.0](https://pub.dev/packages/shazam_identifier/versions/1.0.0)
by Shashwat, distributed under the included MIT license.

Hook uses its own Android recorder and network client. Keeping the standalone
signal processing code here avoids adding a second microphone plugin and
the upstream client's separate metadata service.
