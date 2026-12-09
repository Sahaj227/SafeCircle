import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

typedef Json = Map<String, dynamic>;

class FirebaseApi {
  FirebaseApi({FirebaseFirestore? firestore, FirebaseFunctions? functions})
    : firestore = firestore ?? FirebaseFirestore.instance,
      functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore firestore;
  final FirebaseFunctions functions;

  Future<Object?> call(String name, [Json data = const {}]) async {
    return (await functions.httpsCallable(name).call<Object?>(data)).data;
  }

  Future<Json> map(String name, [Json data = const {}]) async {
    return json(await call(name, data));
  }
}

Json json(Object? value) => Map<String, dynamic>.from(value! as Map);

DateTime? date(Object? value) => switch (value) {
  Timestamp stamp => stamp.toDate(),
  String text => DateTime.tryParse(text),
  _ => null,
};
