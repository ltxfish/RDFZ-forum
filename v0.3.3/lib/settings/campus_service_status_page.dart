import 'package:flutter/material.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';

enum _ProbeState { idle, checking, reachable, failed }

/// The ordinary release page is read-only. Explicit installer/developer
/// provisioning may inject [onUpdateServer], but the page itself does not
/// choose a server, enable a guessed protocol, or send credentials. A probe
/// is sent only when the person explicitly taps the check button.
class CampusServiceStatusPage extends StatefulWidget {
  const CampusServiceStatusPage({super.key, this.onUpdateServer});

  /// Must replace the controller's authenticated backend (and its account
  /// epoch) using a separately confirmed service protocol. It must not send a
  /// token from the old origin to a newly entered origin.
  final Future<void> Function(CampusServerConfig config)? onUpdateServer;

  @override
  State<CampusServiceStatusPage> createState() =>
      _CampusServiceStatusPageState();
}

class _CampusServiceStatusPageState extends State<CampusServiceStatusPage> {
  final _address = TextEditingController();
  final _focus = FocusNode();
  CampusSessionController? _controller;
  CampusBackend? _observedBackend;
  CampusCancellation? _checking;
  int _observedEpoch = -1;
  _ProbeState _state = _ProbeState.idle;
  String? _error, _addressError;
  bool _saving = false;

  String _safeAddress(Uri? address) {
    if (address == null || address.scheme != 'https' || address.host.isEmpty) {
      return '';
    }
    return Uri(
      scheme: address.scheme,
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: address.path,
    ).toString();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = CampusBackendScope.maybeOf(context);
    final backend = next?.backend;
    if (!identical(next, _controller) ||
        !identical(backend, _observedBackend) ||
        (next?.epoch ?? -1) != _observedEpoch) {
      _observedEpoch = next?.epoch ?? -1;
      _checking?.cancel();
      _checking = null;
      _controller = next;
      _observedBackend = backend;
      _state = _ProbeState.idle;
      _error = null;
      _addressError = null;
      _address.text = _safeAddress(backend?.origin);
    }
  }

  bool _stillCurrent(
    CampusSessionController controller,
    CampusBackend backend,
    int epoch,
  ) =>
      mounted &&
      identical(controller, _controller) &&
      identical(backend, controller.backend) &&
      controller.isCurrent(epoch);

  Future<void> _check() async {
    final controller = _controller;
    final backend = controller?.backend;
    if (controller == null ||
        backend == null ||
        !backend.configured ||
        _state == _ProbeState.checking ||
        _saving)
      return;
    final epoch = controller.epoch;
    final signal = CampusCancellation();
    _checking?.cancel();
    _checking = signal;
    setState(() {
      _state = _ProbeState.checking;
      _error = null;
    });
    try {
      // Public health only; no auth header, phone, name, or account identifier.
      final reply = await backend.request(
        CampusOperation.health,
        cancellation: signal,
      );
      if (!_stillCurrent(controller, backend, epoch) ||
          !identical(signal, _checking))
        return;
      if (reply['ready'] != true) {
        setState(() {
          _state = _ProbeState.failed;
          _error = '服务暂未就绪，请稍后重试。';
        });
        return;
      }
      setState(() => _state = _ProbeState.reachable);
    } on CampusApiFailure catch (failure) {
      if (!_stillCurrent(controller, backend, epoch) ||
          !identical(signal, _checking))
        return;
      setState(() {
        _state = failure.kind == CampusFailureKind.cancelled
            ? _ProbeState.idle
            : _ProbeState.failed;
        _error = failure.kind == CampusFailureKind.cancelled
            ? null
            : failure.message;
      });
    } catch (_) {
      if (!_stillCurrent(controller, backend, epoch) ||
          !identical(signal, _checking))
        return;
      setState(() {
        _state = _ProbeState.failed;
        _error = '无法连接服务，请重试。';
      });
    } finally {
      if (identical(signal, _checking)) _checking = null;
    }
  }

  CampusServerConfig _validatedAddress(String raw) {
    final value = raw.trim();
    if (value.length > 2048 ||
        value.contains('\\') ||
        value.codeUnits.any((c) => c <= 32 || c == 127)) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    return CampusServerConfig(value);
  }

  Future<void> _save() async {
    final update = widget.onUpdateServer;
    final controller = _controller;
    if (update == null || controller == null || _saving) return;
    CampusServerConfig config;
    try {
      config = _validatedAddress(_address.text);
    } on CampusApiFailure {
      setState(() => _addressError = '请输入有效的 HTTPS 服务地址。');
      _focus.requestFocus();
      return;
    }
    final current = controller.backend.origin;
    if (current == config.uri) {
      setState(() => _addressError = null);
      _focus.unfocus();
      return;
    }
    if (controller.session != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('更换服务器？'),
          content: const Text('需要退出当前账号。新的服务器不会收到原账号的登录凭据。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('更换'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || !identical(controller, _controller))
        return;
    }
    _focus.unfocus();
    _checking?.cancel();
    _checking = null;
    setState(() {
      _saving = true;
      _state = _ProbeState.idle;
      _addressError = null;
      _error = null;
    });
    try {
      // This callback only provisions the backend. It does not perform a
      // probe or reuse a previous endpoint's token.
      await update(config);
      if (!mounted || !identical(controller, _controller)) return;
      if (!controller.backend.configured ||
          controller.backend.origin != config.uri) {
        setState(() => _addressError = '未能确认新服务地址。');
      } else {
        setState(() => _address.text = _safeAddress(controller.backend.origin));
      }
    } on CampusApiFailure catch (failure) {
      if (mounted) setState(() => _addressError = failure.message);
    } catch (_) {
      if (mounted) setState(() => _addressError = '服务地址未保存，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _checking?.cancel();
    _address.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final backend = _controller?.backend;
    final configured = backend?.configured == true;
    final address = _safeAddress(backend?.origin);
    final hasSession = _controller?.session != null;
    final status = !configured
        ? '未配置服务'
        : switch (_state) {
            _ProbeState.idle => hasSession ? '已登录' : '已配置 · 尚未检查',
            _ProbeState.checking => '正在检查连接',
            _ProbeState.reachable => '服务可达',
            _ProbeState.failed => '暂时不可用',
          };
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('服务连接'),
        backgroundColor: p.background,
        foregroundColor: p.primaryText,
        elevation: 0,
        toolbarHeight: (MediaQuery.textScalerOf(context).scale(17) * 1.35 + 4)
            .clamp(XDims.toolbarHeight, double.infinity),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Icon(
                      _state == _ProbeState.reachable && configured
                          ? Icons.check_circle_outline
                          : _state == _ProbeState.failed || !configured
                          ? Icons.info_outline
                          : Icons.cloud_outlined,
                      size: 24,
                      color: _state == _ProbeState.failed
                          ? p.danger
                          : p.primaryText,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          status,
                          key: const Key('campus-service-status'),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: p.primaryText,
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _error!,
                            style: TextStyle(fontSize: 14, color: p.danger),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_state == _ProbeState.checking &&
                      !MediaQuery.disableAnimationsOf(context))
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.primaryText,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Divider(height: .5, color: p.divider),
            const SizedBox(height: 16),
            if (widget.onUpdateServer == null) ...[
              Text(
                '服务地址',
                style: TextStyle(fontSize: 14, color: p.secondaryText),
              ),
              const SizedBox(height: 8),
              SelectableText(
                address.isEmpty ? '尚未配置' : address,
                key: const Key('campus-service-address'),
                style: TextStyle(fontSize: 16, color: p.primaryText),
              ),
            ] else ...[
              MotionTextField(
                key: const Key('campus-service-address-editor'),
                controller: _address,
                focusNode: _focus,
                enabled: !_saving,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _focus.unfocus(),
                onChanged: (_) {
                  if (_addressError != null)
                    setState(() => _addressError = null);
                },
                style: TextStyle(
                  fontSize: 16,
                  color: p.primaryText,
                  fontWeight: FontWeight.w400,
                ),
                decoration: InputDecoration(
                  labelText: 'HTTPS 服务地址',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  errorText: _addressError,
                  errorMaxLines: 3,
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.strongBorder, width: .7),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.strongBorder, width: .7),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: p.selectionAccent,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('campus-service-save'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '保存中' : '保存地址'),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('campus-service-check'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  shape: const StadiumBorder(),
                  foregroundColor: p.primaryText,
                  side: BorderSide(color: p.strongBorder, width: .7),
                ),
                onPressed:
                    configured && !_saving && _state != _ProbeState.checking
                    ? _check
                    : null,
                icon: const Icon(Icons.sync_rounded, size: 19),
                label: const Text('检查连接'),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '检查不包含个人信息或登录凭据。',
              style: TextStyle(fontSize: 13, color: p.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}
