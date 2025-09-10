import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:udp/udp.dart';

class P2PManager {
  ServerSocket? _server;
  Socket? _peer;
  UDP? _receiver;
  final serverPort = 45679;
  final discoveryPort = 45678;

  Future<void> init() async {
    _receiver = await UDP.bind(Endpoint.any(port: Port(discoveryPort)));
    _receiver!.asStream().listen((datagram) async {
      if (datagram == null) {
        return;
      }
      final msg = String.fromCharCodes(datagram.data);
      debugPrint("Discovery request from ${datagram.address.address}: $msg");

      if (_server != null) {
        final sender = await UDP.bind(Endpoint.any());
        sender.send(
          Uint8List.fromList("HOST:$serverPort".codeUnits),
          Endpoint.unicast(datagram.address, port: Port(datagram.port)),
        );
      }
    });

    monitorWifi();
  }

  Future<void> startServer() async {
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, this.serverPort);
    debugPrint("Server started on port ${this.serverPort}");
    _server!.listen((client) {
      debugPrint("Peer connected: ${client.remoteAddress.address}");
    });
  }

  Future<void> stopServer() async {
    await _server?.close();
    _server = null;
    debugPrint("Server stopped");
  }

  void monitorWifi() {
    Connectivity().onConnectivityChanged.listen((result) async {
      if (result.first == ConnectivityResult.wifi) {
        if (_server == null) {
          await startServer();
        }
      } else {
        await stopServer();
      }
    });
  }

  Future<void> findPeers() async {
    final sender = await UDP.bind(Endpoint.any());
    sender.send(
      Uint8List.fromList("DISCOVER".codeUnits),
      Endpoint.broadcast(port: Port(discoveryPort)),
    );
  }

  Future<void> connectToPeer(String host, int port) async {
    _peer = await Socket.connect(host, port);
    _peer!.listen((data) {
      debugPrint("Received: ${String.fromCharCodes(data)}");
    });
  }

  void sendMessage(String message) {
    _peer?.write(message);
  }
}
