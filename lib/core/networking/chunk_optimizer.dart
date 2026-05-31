import '../logging/logger.dart';

class ChunkOptimizer {
  // Constant chunk sizes in bytes
  static const int chunkSlow = 64 * 1024;     // 64 KB
  static const int chunkNormal = 256 * 1024;  // 256 KB
  static const int chunkFast = 512 * 1024;    // 512 KB
  static const int chunkVeryFast = 1024 * 1024; // 1024 KB

  // Sampling parameters
  static const int sampleWindowSize = 8; // Adjust every 8 chunks
  
  int _currentChunkSize = chunkNormal;
  final List<double> _recentThroughputs = []; // Stores recent MB/s samples

  int get currentChunkSize => _currentChunkSize;

  /// Resets the optimizer back to default settings at the start of a transfer.
  void reset() {
    _currentChunkSize = chunkNormal;
    _recentThroughputs.clear();
  }

  /// Registers a finished chunk write and adjusts chunk size accordingly.
  void registerChunkSample(int bytesTransferred, int timeMs) {
    if (timeMs <= 0 || bytesTransferred <= 0) return;

    // Calculate throughput in Bytes per Millisecond (equivalent to MB/s)
    final double speedMBs = (bytesTransferred / (1024 * 1024)) / (timeMs / 1000.0);
    
    _recentThroughputs.add(speedMBs);
    if (_recentThroughputs.length > sampleWindowSize) {
      _recentThroughputs.removeAt(0);
    }

    // Adjust chunk size based on moving average speed
    final double avgSpeed = _recentThroughputs.reduce((a, b) => a + b) / _recentThroughputs.length;
    _adjustChunkSize(avgSpeed);
  }

  void _adjustChunkSize(double speedMBs) {
    final int previousSize = _currentChunkSize;

    if (speedMBs < 0.5) {
      // Under 500 KB/s
      _currentChunkSize = chunkSlow;
    } else if (speedMBs >= 0.5 && speedMBs < 3.0) {
      // 500 KB/s to 3 MB/s
      _currentChunkSize = chunkNormal;
    } else if (speedMBs >= 3.0 && speedMBs < 10.0) {
      // 3 MB/s to 10 MB/s
      _currentChunkSize = chunkFast;
    } else {
      // Greater than 10 MB/s
      _currentChunkSize = chunkVeryFast;
    }

    if (previousSize != _currentChunkSize) {
      AppLogger.instance.info(
        'ChunkOptimizer',
        'Adaptive chunk size adjusted: ${previousSize ~/ 1024}KB -> ${_currentChunkSize ~/ 1024}KB (Avg Speed: ${speedMBs.toStringAsFixed(2)} MB/s)',
      );
    }
  }
}
