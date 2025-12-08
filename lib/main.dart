import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:screen_protector/screen_protector.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Emprator Boghdady',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const WebViewScreen(),
    );
  }
}

class WebViewScreen extends StatefulWidget {
  const WebViewScreen({super.key});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  late final WebViewController _webViewController;
  double _loadingProgress = 0.0;
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasLoadedSuccessfully = false;
  bool _scriptInjected = false;
  bool _isHandlingFilePicker = false;
  final String _initialUrl = 'https://emprator-boghdady.anmka.com/';

  @override
  void initState() {
    super.initState();
    _initializeWebViewController();
    _initializeScreenProtector();
  }

  void _initializeWebViewController() {
    // Set a proper user agent for YouTube compatibility
    final userAgent = defaultTargetPlatform == TargetPlatform.android
        ? 'Mozilla/5.0 (Linux; Android 10; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36'
        : 'Mozilla/5.0 (iPhone; CPU iPhone OS 14_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/14.0.3 Mobile/15E148 Safari/604.1';

    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(userAgent)
      ..enableZoom(true)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel(
        'FilePickerChannel',
        onMessageReceived: (JavaScriptMessage message) async {
          if (!_isHandlingFilePicker && mounted) {
            debugPrint('📁 File picker requested: ${message.message}');
            await _handleFilePicker();
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            debugPrint('🚀 Page started loading: $url');
            debugPrint('📋 Request headers: X-App-Source: anmka');
            if (mounted) {
              setState(() {
                _loadingProgress = 0.0;
                _isLoading = true;
                _errorMessage = null;
                _scriptInjected = false; // Reset for new page
              });
            }
          },
          onPageFinished: (url) {
            debugPrint('✅ Page finished loading: $url');
            if (mounted) {
              setState(() {
                _loadingProgress = 1.0;
                _isLoading = false;
                _hasLoadedSuccessfully = true;
                _errorMessage = null;
              });
              // Inject JavaScript to handle file inputs and YouTube videos (only once per page)
              if (!_scriptInjected) {
                _injectFilePickerScript();
                _enableYouTubePlayback();
              }
            }
          },
          onWebResourceError: (error) {
            debugPrint('❌ WebView Error: ${error.description}');
            if (!_hasLoadedSuccessfully) {
              if (mounted) {
                setState(() {
                  _errorMessage = 'خطأ في تحميل الصفحة: ${error.description}';
                  _isLoading = false;
                });
              }
            }
          },
          onNavigationRequest: (request) async {
            final url = request.url;
            debugPrint('🧭 Navigation request: $url');

            // Handle Android Intent URLs specially
            if (url.startsWith('intent://')) {
              try {
                // Parse the intent URL to extract the actual scheme and package
                // Format: intent://...#Intent;scheme=SCHEME;package=PACKAGE;end
                final intentMatch = RegExp(
                  r'intent://(.+)#Intent;scheme=([^;]+);package=([^;]+);end',
                ).firstMatch(url);

                if (intentMatch != null) {
                  final scheme = intentMatch.group(2);
                  final packageName = intentMatch.group(3);
                  final path = intentMatch.group(1);

                  // Try the app-specific scheme first (e.g., fb-messenger://)
                  final appUrl = '$scheme://$path';
                  debugPrint('🔄 Trying app URL: $appUrl');

                  try {
                    final uri = Uri.parse(appUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                      debugPrint('✅ Opened with app scheme: $appUrl');
                      return NavigationDecision.prevent;
                    }
                  } catch (e) {
                    debugPrint('⚠️ App scheme failed, trying package: $e');
                  }

                  // If app scheme fails, try opening the package directly
                  final marketUrl = 'market://details?id=$packageName';
                  try {
                    final uri = Uri.parse(marketUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                      debugPrint('✅ Opened Play Store for: $packageName');
                    }
                  } catch (e) {
                    debugPrint('❌ Could not open app or Play Store: $e');
                  }
                }
              } catch (e) {
                debugPrint('❌ Error parsing intent URL: $e');
              }
              return NavigationDecision.prevent;
            }

            // Allow YouTube URLs to load in WebView
            if (url.contains('youtube.com') ||
                url.contains('youtu.be') ||
                url.contains('googlevideo.com') ||
                url.contains('ytimg.com')) {
              debugPrint('📺 Allowing YouTube URL: $url');
              return NavigationDecision.navigate;
            }

            // Check if it's an external URL scheme (WhatsApp, tel, mailto, etc.)
            if (url.startsWith('whatsapp://') ||
                url.startsWith('tel:') ||
                url.startsWith('mailto:') ||
                url.startsWith('sms:') ||
                url.startsWith('fb://') ||
                url.startsWith('fb-messenger://') ||
                url.startsWith('instagram://') ||
                url.startsWith('twitter://') ||
                url.startsWith('tg://')) {
              // Try to launch the external app
              try {
                final uri = Uri.parse(url);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                  debugPrint('✅ Opened external app: $url');
                } else {
                  debugPrint('❌ Cannot launch: $url');
                }
              } catch (e) {
                debugPrint('❌ Error launching URL: $e');
              }
              return NavigationDecision.prevent;
            }

            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(
        Uri.parse(_initialUrl),
        headers: {
          'X-App-Source': 'anmka', // <-- الهيدر اللي بيتأكد منه السيرفر
        },
      );

    // Configure Android-specific settings for video playback
    if (defaultTargetPlatform == TargetPlatform.android) {
      final androidController =
          _webViewController.platform as AndroidWebViewController;
      androidController.setMediaPlaybackRequiresUserGesture(false);
    }

    // Print header when app opens
    debugPrint('🔧 WebView initialized');
    debugPrint('📋 Headers being sent: X-App-Source: anmka');
    debugPrint('🌐 Loading URL: $_initialUrl');
    debugPrint('🎥 Video playback enabled: true');
  }

  /// Initialize screen protection on Android/iOS
  Future<void> _initializeScreenProtector() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        debugPrint('🛡️ Enabling Android screen protection...');
        await ScreenProtector.protectDataLeakageOn();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        debugPrint('🛡️ Enabling iOS screenshot prevention...');
        await ScreenProtector.preventScreenshotOn();
      }
    } catch (e) {
      debugPrint('❌ ScreenProtector init error: $e');
    }
  }

  void _refreshWebView() {
    debugPrint('🔄 Refreshing WebView...');
    if (mounted) {
      setState(() {
        _loadingProgress = 0.0;
        _isLoading = true;
        _errorMessage = null;
        _hasLoadedSuccessfully = false;
        _scriptInjected = false;
      });
    }
    try {
      _webViewController.reload();
    } catch (e) {
      debugPrint('❌ Error reloading WebView: $e');
    }
  }

  /// Inject JavaScript to intercept file input clicks
  Future<void> _injectFilePickerScript() async {
    if (_scriptInjected) {
      return; // Already injected
    }

    const script = '''
      (function() {
        // Prevent multiple injections
        if (window._filePickerInjected) {
          return;
        }
        window._filePickerInjected = true;
        
        let observer = null;
        
        // Override all file inputs
        function setupFileInputs() {
          try {
            const fileInputs = document.querySelectorAll('input[type="file"]');
            fileInputs.forEach(function(input) {
              // Skip if already processed
              if (input.dataset.flutterFilePicker === 'true') {
                return;
              }
              
              // Mark as processed
              input.dataset.flutterFilePicker = 'true';
              
              // Add click listener
              input.addEventListener('click', function(e) {
                try {
                  e.preventDefault();
                  e.stopPropagation();
                  
                  // Store the input element ID or create one if it doesn't exist
                  if (!input.id) {
                    input.id = 'file_input_' + Date.now();
                  }
                  
                  // Call Flutter channel
                  if (window.FilePickerChannel) {
                    window.FilePickerChannel.postMessage(input.id);
                  } else {
                    console.warn('FilePickerChannel not available');
                  }
                } catch (err) {
                  console.error('Error in file picker handler:', err);
                }
              }, true);
            });
          } catch (err) {
            console.error('Error setting up file inputs:', err);
          }
        }
        
        // Setup on page load
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', setupFileInputs);
        } else {
          setupFileInputs();
        }
        
        // Also setup when new content is added (for dynamic forms)
        // Use a debounced observer to avoid excessive calls
        let setupTimeout = null;
        observer = new MutationObserver(function(mutations) {
          if (setupTimeout) {
            clearTimeout(setupTimeout);
          }
          setupTimeout = setTimeout(function() {
            setupFileInputs();
          }, 300);
        });
        
        if (document.body) {
          observer.observe(document.body, {
            childList: true,
            subtree: true
          });
        }
      })();
    ''';

    try {
      await _webViewController.runJavaScript(script);
      if (mounted) {
        setState(() {
          _scriptInjected = true;
        });
      }
      debugPrint('✅ File picker script injected');
    } catch (e) {
      debugPrint('❌ Error injecting file picker script: $e');
      // Don't mark as injected if it failed
    }
  }

  /// Handle file picker selection
  Future<void> _handleFilePicker() async {
    if (_isHandlingFilePicker || !mounted) {
      return;
    }

    _isHandlingFilePicker = true;
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );

      if (result != null &&
          result.files.isNotEmpty &&
          result.files.single.path != null) {
        final filePath = result.files.single.path!;
        final fileName = result.files.single.name;
        final fileSize = result.files.single.size;

        // Check file size (limit to 10MB to avoid memory issues)
        if (fileSize > 10 * 1024 * 1024) {
          debugPrint('⚠️ File too large: ${fileSize / 1024 / 1024}MB');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('الملف كبير جداً. الحد الأقصى 10 ميجابايت'),
                duration: Duration(seconds: 3),
              ),
            );
          }
          return;
        }

        debugPrint('📁 File selected: $fileName ($fileSize bytes)');

        // Read file as bytes from the file path
        final file = File(filePath);
        if (!await file.exists()) {
          debugPrint('❌ File does not exist: $filePath');
          return;
        }

        final bytes = await file.readAsBytes();

        // Convert to base64
        final base64String = base64Encode(bytes);

        // Get file MIME type
        final mimeType = result.files.single.extension != null
            ? _getMimeType(result.files.single.extension!)
            : 'image/jpeg';

        // Inject file into the last clicked file input
        await _injectFileIntoInput(base64String, fileName, mimeType);
      } else {
        debugPrint('ℹ️ No file selected');
      }
    } catch (e) {
      debugPrint('❌ Error picking file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطأ في اختيار الملف: ${e.toString()}'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      _isHandlingFilePicker = false;
    }
  }

  /// Inject selected file into the file input
  Future<void> _injectFileIntoInput(
    String base64Data,
    String fileName,
    String mimeType,
  ) async {
    if (!mounted) return;

    // Escape special characters in JavaScript strings
    final escapedFileName = fileName
        .replaceAll("'", "\\'")
        .replaceAll('"', '\\"');

    // JavaScript to create a File object and set it to the input
    final script =
        '''
      (function() {
        try {
          // Find the last file input that was clicked
          const fileInputs = document.querySelectorAll('input[type="file"]');
          let targetInput = null;
          
          // Try to find the most recently interacted input
          for (let i = fileInputs.length - 1; i >= 0; i--) {
            const input = fileInputs[i];
            if (input.id && input.id.startsWith('file_input_')) {
              targetInput = input;
              break;
            }
          }
          
          // If no ID found, use the last file input
          if (!targetInput && fileInputs.length > 0) {
            targetInput = fileInputs[fileInputs.length - 1];
          }
          
          if (targetInput) {
            // Convert base64 to blob
            function base64ToBlob(base64, mimeType) {
              try {
                const byteCharacters = atob(base64);
                const byteNumbers = new Array(byteCharacters.length);
                for (let i = 0; i < byteCharacters.length; i++) {
                  byteNumbers[i] = byteCharacters.charCodeAt(i);
                }
                const byteArray = new Uint8Array(byteNumbers);
                return new Blob([byteArray], {type: mimeType});
              } catch (err) {
                console.error('Error converting base64 to blob:', err);
                return null;
              }
            }
            
            const base64Data = '$base64Data';
            const mimeType = '$mimeType';
            const fileName = '$escapedFileName';
            
            const blob = base64ToBlob(base64Data, mimeType);
            if (!blob) {
              console.error('Failed to create blob');
              return;
            }
            
            const file = new File([blob], fileName, {type: mimeType});
            
            // Create a DataTransfer object to set the file
            const dataTransfer = new DataTransfer();
            dataTransfer.items.add(file);
            targetInput.files = dataTransfer.files;
            
            // Trigger change event
            const event = new Event('change', { bubbles: true });
            targetInput.dispatchEvent(event);
            
            // Also trigger input event for better compatibility
            const inputEvent = new Event('input', { bubbles: true });
            targetInput.dispatchEvent(inputEvent);
            
            console.log('✅ File injected:', fileName);
          } else {
            console.warn('⚠️ No file input found');
          }
        } catch (err) {
          console.error('❌ Error injecting file:', err);
        }
      })();
    ''';

    try {
      await _webViewController.runJavaScript(script);
      debugPrint('✅ File injected into input');
    } catch (e) {
      debugPrint('❌ Error injecting file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('خطأ في رفع الملف'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// Enable YouTube video playback in WebView
  Future<void> _enableYouTubePlayback() async {
    const script = '''
      (function() {
        try {
          // Enable autoplay for iframes (YouTube embeds)
          const iframes = document.querySelectorAll('iframe[src*="youtube.com"], iframe[src*="youtu.be"]');
          iframes.forEach(function(iframe) {
            iframe.setAttribute('allow', 'autoplay; encrypted-media; picture-in-picture');
            iframe.setAttribute('allowfullscreen', 'true');
          });
          
          // Also handle dynamically added iframes
          const observer = new MutationObserver(function(mutations) {
            mutations.forEach(function(mutation) {
              mutation.addedNodes.forEach(function(node) {
                if (node.nodeType === 1) {
                  const newIframes = node.querySelectorAll ? node.querySelectorAll('iframe[src*="youtube.com"], iframe[src*="youtu.be"]') : [];
                  newIframes.forEach(function(iframe) {
                    iframe.setAttribute('allow', 'autoplay; encrypted-media; picture-in-picture');
                    iframe.setAttribute('allowfullscreen', 'true');
                  });
                }
              });
            });
          });
          
          if (document.body) {
            observer.observe(document.body, {
              childList: true,
              subtree: true
            });
          }
          
          console.log('✅ YouTube playback enabled');
        } catch (err) {
          console.error('❌ Error enabling YouTube playback:', err);
        }
      })();
    ''';

    try {
      await _webViewController.runJavaScript(script);
      debugPrint('✅ YouTube playback script injected');
    } catch (e) {
      debugPrint('❌ Error injecting YouTube playback script: $e');
    }
  }

  /// Get MIME type from file extension
  String _getMimeType(String extension) {
    final mimeTypes = {
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'gif': 'image/gif',
      'webp': 'image/webp',
      'bmp': 'image/bmp',
      'svg': 'image/svg+xml',
    };
    return mimeTypes[extension.toLowerCase()] ?? 'image/jpeg';
  }

  @override
  void dispose() {
    // Disable screen protection when leaving
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        ScreenProtector.protectDataLeakageOff();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        ScreenProtector.preventScreenshotOff();
      }
    } catch (e) {
      debugPrint('❌ Error disabling screen protection: $e');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            _refreshWebView();
          },
          child: Stack(
            children: [
              WebViewWidget(controller: _webViewController),
              if (_isLoading && _loadingProgress < 1.0)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: _loadingProgress,
                    backgroundColor: Colors.grey[200],
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.blue[700]!,
                    ),
                    minHeight: 3,
                  ),
                ),
              if (_errorMessage != null && !_isLoading)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    color: Colors.red[100],
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.red),
                          onPressed: () {
                            setState(() {
                              _errorMessage = null;
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
