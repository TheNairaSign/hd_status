/// The only files HD Status accepts: photos and videos. Anything else (an
/// APK, a PDF, an audio file) is refused before any probing or encoding.
library;

const _imageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'};
const _videoExtensions = {'mp4', 'mov', 'm4v', '3gp', '3gpp', 'mkv', 'webm'};

const kOnlyPhotosAndVideos = 'HD Status only works with photos and videos. Choose a photo or video instead.';

/// Judged by extension, which is what the native probe also keys its MIME
/// type on, so this and the probe can't disagree about a file.
bool isPhotoOrVideo(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return false;
  final ext = path.substring(dot + 1).toLowerCase();
  return _imageExtensions.contains(ext) || _videoExtensions.contains(ext);
}
