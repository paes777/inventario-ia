import 'package:shared_preferences/shared_preferences.dart';

class Ajustes {
  Ajustes({
    required this.apiKey,
    required this.modelo,
    required this.responsable,
    required this.instrucciones,
    required this.recortar,
  });

  /// Modelo que se usa si el usuario no elige otro en Ajustes.
  static const modeloPorDefecto = 'gemini-3.6-flash';

  String apiKey;
  String modelo;
  String responsable;
  String instrucciones;
  bool recortar;

  static Future<Ajustes> cargar() async {
    final sp = await SharedPreferences.getInstance();
    return Ajustes(
      apiKey: sp.getString('api_key') ?? '',
      modelo: sp.getString('modelo') ?? modeloPorDefecto,
      responsable: sp.getString('responsable') ?? '',
      instrucciones: sp.getString('instrucciones') ?? '',
      recortar: sp.getBool('recortar') ?? true,
    );
  }

  Future<void> guardar() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('api_key', apiKey.trim());
    await sp.setString('modelo', modelo.trim());
    await sp.setString('responsable', responsable.trim());
    await sp.setString('instrucciones', instrucciones.trim());
    await sp.setBool('recortar', recortar);
  }
}
