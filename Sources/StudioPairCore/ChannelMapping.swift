import Foundation

public enum ChannelMapping {
    public static func map(
        mode: AudioPairMode,
        swapped: Bool,
        leftChannelCount: Int,
        rightChannelCount: Int
    ) -> StereoChannelMap {
        let leftCount = max(leftChannelCount, 1)
        let rightCount = max(rightChannelCount, 1)
        let leftChannels = Array(1...UInt32(leftCount))
        let rightStart = UInt32(leftCount) + 1
        let rightChannels = Array(rightStart..<(rightStart + UInt32(rightCount)))

        switch mode {
        case .mirror:
            // stacked=1 is Core Audio's Multi-Output layout: every sub-device is
            // fed the same stereo stream, and the aggregate exposes one stereo pair.
            return StereoChannelMap(
                stacked: true,
                preferredLeft: 1,
                preferredRight: min(2, UInt32(leftCount)),
                leftDisplayOutputChannels: leftChannels,
                rightDisplayOutputChannels: Array(1...UInt32(rightCount))
            )
        case .stereo:
            // stacked=0 concatenates sub-device channels so Left can own 1/2 and
            // Right can own the following pair. stacked=1 collapses the aggregate
            // to two channels and cannot address the second display.
            let leftPreferred = leftChannels[0]
            let rightPreferred = rightChannels[0]
            if swapped {
                return StereoChannelMap(
                    stacked: false,
                    preferredLeft: rightPreferred,
                    preferredRight: leftPreferred,
                    leftDisplayOutputChannels: rightChannels,
                    rightDisplayOutputChannels: leftChannels
                )
            }
            return StereoChannelMap(
                stacked: false,
                preferredLeft: leftPreferred,
                preferredRight: rightPreferred,
                leftDisplayOutputChannels: leftChannels,
                rightDisplayOutputChannels: rightChannels
            )
        }
    }

    public static func swappedFlag(current: Bool) -> Bool {
        !current
    }
}
