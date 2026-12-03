#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL KBTryPlayAudioPlayerNode(AVAudioPlayerNode *player);

FOUNDATION_EXPORT BOOL KBTryInstallInputTap(
    AVAudioInputNode *input,
    AVAudioFormat *format,
    AVAudioNodeTapBlock block
);

NS_ASSUME_NONNULL_END
