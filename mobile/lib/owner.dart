part of 'main.dart';

/// Run the existing owner workspace inside COSMOS, restricted to our own origin.
class OwnerDesk extends StatefulWidget {
  const OwnerDesk({super.key, required this.api, required this.onExit});
  final StoreApi api;
  final Future<void> Function() onExit;
  @override
  State<OwnerDesk> createState() => _OwnerDeskState();
}

class _OwnerDeskState extends State<OwnerDesk> {
  final desk = Uri.parse(
    StoreApi.base,
  ).replace(path: '/admin', query: 'app=owner');
  late final WebViewController controller;
  String problem = '';
  bool ready = false, leaving = false;
  bool trusted(String? url) {
    final uri = Uri.tryParse(url ?? '');
    return uri != null &&
        uri.scheme == 'https' &&
        uri.origin == desk.origin &&
        uri.path == '/admin' &&
        uri.query == 'app=owner';
  }

  @override
  void initState() {
    super.initState();
    controller = WebViewController();
    unawaited(setup());
  }

  Future<void> exit() async {
    if (leaving || !mounted) return;
    leaving = true;
    await widget.onExit();
  }

  Future<void> setup() async {
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) async {
            if (trusted(r.url)) return NavigationDecision.navigate;
            final uri = Uri.tryParse(r.url);
            if (uri?.scheme == 'tel' &&
                RegExp(r'^tel:[0-9+]+$').hasMatch(r.url))
              await launchUrl(uri!);
            return NavigationDecision.prevent;
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame == true && mounted)
              setState(() => problem = 'Unable to reach the store.');
          },
          onPageFinished: (s) async {
            if (!mounted ||
                !trusted(s) ||
                !trusted(await controller.currentUrl()))
              return;
            final token = widget.api.token;
            if (!mounted || token == null) return;
            await controller.runJavaScript(
              "if(location.href===${jsonEncode(desk.toString())}){sessionStorage.token=${jsonEncode(token)}; window.dispatchEvent(new Event('owner-ready'));}",
            );
            if (mounted) setState(() => ready = true);
          },
        ),
      );
      await controller.addJavaScriptChannel(
        'CosmosOwner',
        onMessageReceived: (message) async {
          if (!mounted || !trusted(await controller.currentUrl()) || !mounted)
            return;
          if (message.message == 'logout') {
            await exit();
            return;
          }
          if (message.message.startsWith('csv:')) {
            try {
              final file = await FilePicker.platform.saveFile(
                dialogTitle: 'Save COSMOS spreadsheet',
                fileName: 'COSMOS-inventory.csv',
                bytes: utf8.encode(message.message.substring(4)),
              );
              if (mounted && file != null)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Spreadsheet saved')),
                );
            } catch (_) {
              if (mounted)
                setState(() => problem = 'Could not save the spreadsheet.');
            }
          }
        },
      );
      await controller.setOnJavaScriptConfirmDialog((r) async {
        if (!mounted) return false;
        return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Confirm change'),
                content: Text(r.message),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Confirm'),
                  ),
                ],
              ),
            ) ??
            false;
      });
      await controller.setOnJavaScriptTextInputDialog((r) async {
        if (!mounted) return '';
        String value = '1';
        return await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(r.message),
                content: TextFormField(
                  initialValue: value,
                  keyboardType: TextInputType.number,
                  onChanged: (text) => value = text,
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, ''),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, value),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ) ??
            '';
      });
      final platform = controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setOnShowFileSelector((params) async {
          final files = await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['csv', 'xlsx'],
          );
          final path = files?.files.single.path;
          return path == null ? <String>[] : [Uri.file(path).toString()];
        });
      }
      await controller.loadRequest(desk);
    } catch (_) {
      if (mounted) setState(() => problem = 'Unable to load owner controls.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('COSMOS · Owner'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () {
            setState(() {
              problem = '';
              ready = false;
            });
            controller.loadRequest(desk);
          },
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Sign out',
          onPressed: exit,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (problem.isNotEmpty) Text(problem),
          if (!ready && problem.isEmpty) const LinearProgressIndicator(),
          Expanded(child: WebViewWidget(controller: controller)),
        ],
      ),
    ),
  );
}
