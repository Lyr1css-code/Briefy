import 'dart:io';

/// Проверяет, является ли ошибка SocketException (нет сети).
bool isSocketError(Object error) => error is SocketException;
