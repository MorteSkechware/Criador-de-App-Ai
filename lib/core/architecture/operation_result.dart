/// Resultado padronizado para operações dos módulos novos.
class OperationResult<T> {
  const OperationResult.success(this.value, {this.messages = const []})
      : isSuccess = true,
        error = null;

  const OperationResult.failure(this.error, {this.messages = const []})
      : isSuccess = false,
        value = null;

  final bool isSuccess;
  final T? value;
  final String? error;
  final List<String> messages;
}
