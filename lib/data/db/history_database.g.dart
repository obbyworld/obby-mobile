// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'history_database.dart';

// ignore_for_file: type=lint
class Networks extends Table with TableInfo<Networks, NetworkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Networks(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY AUTOINCREMENT',
  );
  static const VerificationMeta _addressMeta = const VerificationMeta(
    'address',
  );
  late final GeneratedColumn<String> address = GeneratedColumn<String>(
    'address',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _loginMeta = const VerificationMeta('login');
  late final GeneratedColumn<String> login = GeneratedColumn<String>(
    'login',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _bouncerNetworkMeta = const VerificationMeta(
    'bouncerNetwork',
  );
  late final GeneratedColumn<String> bouncerNetwork = GeneratedColumn<String>(
    'bouncer_network',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _caughtUpMsMeta = const VerificationMeta(
    'caughtUpMs',
  );
  late final GeneratedColumn<int> caughtUpMs = GeneratedColumn<int>(
    'caught_up_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    address,
    login,
    bouncerNetwork,
    caughtUpMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'networks';
  @override
  VerificationContext validateIntegrity(
    Insertable<NetworkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('address')) {
      context.handle(
        _addressMeta,
        address.isAcceptableOrUnknown(data['address']!, _addressMeta),
      );
    } else if (isInserting) {
      context.missing(_addressMeta);
    }
    if (data.containsKey('login')) {
      context.handle(
        _loginMeta,
        login.isAcceptableOrUnknown(data['login']!, _loginMeta),
      );
    } else if (isInserting) {
      context.missing(_loginMeta);
    }
    if (data.containsKey('bouncer_network')) {
      context.handle(
        _bouncerNetworkMeta,
        bouncerNetwork.isAcceptableOrUnknown(
          data['bouncer_network']!,
          _bouncerNetworkMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bouncerNetworkMeta);
    }
    if (data.containsKey('caught_up_ms')) {
      context.handle(
        _caughtUpMsMeta,
        caughtUpMs.isAcceptableOrUnknown(
          data['caught_up_ms']!,
          _caughtUpMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {address, login, bouncerNetwork},
  ];
  @override
  NetworkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NetworkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      address: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address'],
      )!,
      login: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}login'],
      )!,
      bouncerNetwork: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bouncer_network'],
      )!,
      caughtUpMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}caught_up_ms'],
      ),
    );
  }

  @override
  Networks createAlias(String alias) {
    return Networks(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const [
    'UNIQUE (address, login, bouncer_network)',
  ];
  @override
  bool get dontWriteConstraints => true;
}

class NetworkRow extends DataClass implements Insertable<NetworkRow> {
  final int id;
  final String address;
  final String login;
  final String bouncerNetwork;
  final int? caughtUpMs;
  const NetworkRow({
    required this.id,
    required this.address,
    required this.login,
    required this.bouncerNetwork,
    this.caughtUpMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['address'] = Variable<String>(address);
    map['login'] = Variable<String>(login);
    map['bouncer_network'] = Variable<String>(bouncerNetwork);
    if (!nullToAbsent || caughtUpMs != null) {
      map['caught_up_ms'] = Variable<int>(caughtUpMs);
    }
    return map;
  }

  NetworksCompanion toCompanion(bool nullToAbsent) {
    return NetworksCompanion(
      id: Value(id),
      address: Value(address),
      login: Value(login),
      bouncerNetwork: Value(bouncerNetwork),
      caughtUpMs: caughtUpMs == null && nullToAbsent
          ? const Value.absent()
          : Value(caughtUpMs),
    );
  }

  factory NetworkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NetworkRow(
      id: serializer.fromJson<int>(json['id']),
      address: serializer.fromJson<String>(json['address']),
      login: serializer.fromJson<String>(json['login']),
      bouncerNetwork: serializer.fromJson<String>(json['bouncer_network']),
      caughtUpMs: serializer.fromJson<int?>(json['caught_up_ms']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'address': serializer.toJson<String>(address),
      'login': serializer.toJson<String>(login),
      'bouncer_network': serializer.toJson<String>(bouncerNetwork),
      'caught_up_ms': serializer.toJson<int?>(caughtUpMs),
    };
  }

  NetworkRow copyWith({
    int? id,
    String? address,
    String? login,
    String? bouncerNetwork,
    Value<int?> caughtUpMs = const Value.absent(),
  }) => NetworkRow(
    id: id ?? this.id,
    address: address ?? this.address,
    login: login ?? this.login,
    bouncerNetwork: bouncerNetwork ?? this.bouncerNetwork,
    caughtUpMs: caughtUpMs.present ? caughtUpMs.value : this.caughtUpMs,
  );
  NetworkRow copyWithCompanion(NetworksCompanion data) {
    return NetworkRow(
      id: data.id.present ? data.id.value : this.id,
      address: data.address.present ? data.address.value : this.address,
      login: data.login.present ? data.login.value : this.login,
      bouncerNetwork: data.bouncerNetwork.present
          ? data.bouncerNetwork.value
          : this.bouncerNetwork,
      caughtUpMs: data.caughtUpMs.present
          ? data.caughtUpMs.value
          : this.caughtUpMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NetworkRow(')
          ..write('id: $id, ')
          ..write('address: $address, ')
          ..write('login: $login, ')
          ..write('bouncerNetwork: $bouncerNetwork, ')
          ..write('caughtUpMs: $caughtUpMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, address, login, bouncerNetwork, caughtUpMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetworkRow &&
          other.id == this.id &&
          other.address == this.address &&
          other.login == this.login &&
          other.bouncerNetwork == this.bouncerNetwork &&
          other.caughtUpMs == this.caughtUpMs);
}

class NetworksCompanion extends UpdateCompanion<NetworkRow> {
  final Value<int> id;
  final Value<String> address;
  final Value<String> login;
  final Value<String> bouncerNetwork;
  final Value<int?> caughtUpMs;
  const NetworksCompanion({
    this.id = const Value.absent(),
    this.address = const Value.absent(),
    this.login = const Value.absent(),
    this.bouncerNetwork = const Value.absent(),
    this.caughtUpMs = const Value.absent(),
  });
  NetworksCompanion.insert({
    this.id = const Value.absent(),
    required String address,
    required String login,
    required String bouncerNetwork,
    this.caughtUpMs = const Value.absent(),
  }) : address = Value(address),
       login = Value(login),
       bouncerNetwork = Value(bouncerNetwork);
  static Insertable<NetworkRow> custom({
    Expression<int>? id,
    Expression<String>? address,
    Expression<String>? login,
    Expression<String>? bouncerNetwork,
    Expression<int>? caughtUpMs,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (address != null) 'address': address,
      if (login != null) 'login': login,
      if (bouncerNetwork != null) 'bouncer_network': bouncerNetwork,
      if (caughtUpMs != null) 'caught_up_ms': caughtUpMs,
    });
  }

  NetworksCompanion copyWith({
    Value<int>? id,
    Value<String>? address,
    Value<String>? login,
    Value<String>? bouncerNetwork,
    Value<int?>? caughtUpMs,
  }) {
    return NetworksCompanion(
      id: id ?? this.id,
      address: address ?? this.address,
      login: login ?? this.login,
      bouncerNetwork: bouncerNetwork ?? this.bouncerNetwork,
      caughtUpMs: caughtUpMs ?? this.caughtUpMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (address.present) {
      map['address'] = Variable<String>(address.value);
    }
    if (login.present) {
      map['login'] = Variable<String>(login.value);
    }
    if (bouncerNetwork.present) {
      map['bouncer_network'] = Variable<String>(bouncerNetwork.value);
    }
    if (caughtUpMs.present) {
      map['caught_up_ms'] = Variable<int>(caughtUpMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NetworksCompanion(')
          ..write('id: $id, ')
          ..write('address: $address, ')
          ..write('login: $login, ')
          ..write('bouncerNetwork: $bouncerNetwork, ')
          ..write('caughtUpMs: $caughtUpMs')
          ..write(')'))
        .toString();
  }
}

class Chats extends Table with TableInfo<Chats, ChatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Chats(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY AUTOINCREMENT',
  );
  static const VerificationMeta _networkMeta = const VerificationMeta(
    'network',
  );
  late final GeneratedColumn<int> network = GeneratedColumn<int>(
    'network',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES networks(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _targetMeta = const VerificationMeta('target');
  late final GeneratedColumn<String> target = GeneratedColumn<String>(
    'target',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _readMsMeta = const VerificationMeta('readMs');
  late final GeneratedColumn<int> readMs = GeneratedColumn<int>(
    'read_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [id, network, target, readMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('network')) {
      context.handle(
        _networkMeta,
        network.isAcceptableOrUnknown(data['network']!, _networkMeta),
      );
    } else if (isInserting) {
      context.missing(_networkMeta);
    }
    if (data.containsKey('target')) {
      context.handle(
        _targetMeta,
        target.isAcceptableOrUnknown(data['target']!, _targetMeta),
      );
    } else if (isInserting) {
      context.missing(_targetMeta);
    }
    if (data.containsKey('read_ms')) {
      context.handle(
        _readMsMeta,
        readMs.isAcceptableOrUnknown(data['read_ms']!, _readMsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {network, target},
  ];
  @override
  ChatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      network: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}network'],
      )!,
      target: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target'],
      )!,
      readMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}read_ms'],
      ),
    );
  }

  @override
  Chats createAlias(String alias) {
    return Chats(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['UNIQUE (network, target)'];
  @override
  bool get dontWriteConstraints => true;
}

class ChatRow extends DataClass implements Insertable<ChatRow> {
  final int id;
  final int network;
  final String target;
  final int? readMs;
  const ChatRow({
    required this.id,
    required this.network,
    required this.target,
    this.readMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['network'] = Variable<int>(network);
    map['target'] = Variable<String>(target);
    if (!nullToAbsent || readMs != null) {
      map['read_ms'] = Variable<int>(readMs);
    }
    return map;
  }

  ChatsCompanion toCompanion(bool nullToAbsent) {
    return ChatsCompanion(
      id: Value(id),
      network: Value(network),
      target: Value(target),
      readMs: readMs == null && nullToAbsent
          ? const Value.absent()
          : Value(readMs),
    );
  }

  factory ChatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatRow(
      id: serializer.fromJson<int>(json['id']),
      network: serializer.fromJson<int>(json['network']),
      target: serializer.fromJson<String>(json['target']),
      readMs: serializer.fromJson<int?>(json['read_ms']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'network': serializer.toJson<int>(network),
      'target': serializer.toJson<String>(target),
      'read_ms': serializer.toJson<int?>(readMs),
    };
  }

  ChatRow copyWith({
    int? id,
    int? network,
    String? target,
    Value<int?> readMs = const Value.absent(),
  }) => ChatRow(
    id: id ?? this.id,
    network: network ?? this.network,
    target: target ?? this.target,
    readMs: readMs.present ? readMs.value : this.readMs,
  );
  ChatRow copyWithCompanion(ChatsCompanion data) {
    return ChatRow(
      id: data.id.present ? data.id.value : this.id,
      network: data.network.present ? data.network.value : this.network,
      target: data.target.present ? data.target.value : this.target,
      readMs: data.readMs.present ? data.readMs.value : this.readMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatRow(')
          ..write('id: $id, ')
          ..write('network: $network, ')
          ..write('target: $target, ')
          ..write('readMs: $readMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, network, target, readMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatRow &&
          other.id == this.id &&
          other.network == this.network &&
          other.target == this.target &&
          other.readMs == this.readMs);
}

class ChatsCompanion extends UpdateCompanion<ChatRow> {
  final Value<int> id;
  final Value<int> network;
  final Value<String> target;
  final Value<int?> readMs;
  const ChatsCompanion({
    this.id = const Value.absent(),
    this.network = const Value.absent(),
    this.target = const Value.absent(),
    this.readMs = const Value.absent(),
  });
  ChatsCompanion.insert({
    this.id = const Value.absent(),
    required int network,
    required String target,
    this.readMs = const Value.absent(),
  }) : network = Value(network),
       target = Value(target);
  static Insertable<ChatRow> custom({
    Expression<int>? id,
    Expression<int>? network,
    Expression<String>? target,
    Expression<int>? readMs,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (network != null) 'network': network,
      if (target != null) 'target': target,
      if (readMs != null) 'read_ms': readMs,
    });
  }

  ChatsCompanion copyWith({
    Value<int>? id,
    Value<int>? network,
    Value<String>? target,
    Value<int?>? readMs,
  }) {
    return ChatsCompanion(
      id: id ?? this.id,
      network: network ?? this.network,
      target: target ?? this.target,
      readMs: readMs ?? this.readMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (network.present) {
      map['network'] = Variable<int>(network.value);
    }
    if (target.present) {
      map['target'] = Variable<String>(target.value);
    }
    if (readMs.present) {
      map['read_ms'] = Variable<int>(readMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatsCompanion(')
          ..write('id: $id, ')
          ..write('network: $network, ')
          ..write('target: $target, ')
          ..write('readMs: $readMs')
          ..write(')'))
        .toString();
  }
}

class Messages extends Table with TableInfo<Messages, SavedMessage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Messages(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY AUTOINCREMENT',
  );
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _timeMsMeta = const VerificationMeta('timeMs');
  late final GeneratedColumn<int> timeMs = GeneratedColumn<int>(
    'time_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _msgidMeta = const VerificationMeta('msgid');
  late final GeneratedColumn<String> msgid = GeneratedColumn<String>(
    'msgid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  late final GeneratedColumnWithTypeConverter<ChatMessage?, String> message =
      GeneratedColumn<String>(
        'message',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: 'NOT NULL',
      ).withConverter<ChatMessage?>(Messages.$convertermessage);
  static const VerificationMeta _unreadWeightMeta = const VerificationMeta(
    'unreadWeight',
  );
  late final GeneratedColumn<int> unreadWeight = GeneratedColumn<int>(
    'unread_weight',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _wordsMeta = const VerificationMeta('words');
  late final GeneratedColumn<String> words = GeneratedColumn<String>(
    'words',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _marksMeta = const VerificationMeta('marks');
  late final GeneratedColumn<String> marks = GeneratedColumn<String>(
    'marks',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    chat,
    timeMs,
    msgid,
    message,
    unreadWeight,
    words,
    marks,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<SavedMessage> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    if (data.containsKey('time_ms')) {
      context.handle(
        _timeMsMeta,
        timeMs.isAcceptableOrUnknown(data['time_ms']!, _timeMsMeta),
      );
    } else if (isInserting) {
      context.missing(_timeMsMeta);
    }
    if (data.containsKey('msgid')) {
      context.handle(
        _msgidMeta,
        msgid.isAcceptableOrUnknown(data['msgid']!, _msgidMeta),
      );
    }
    if (data.containsKey('unread_weight')) {
      context.handle(
        _unreadWeightMeta,
        unreadWeight.isAcceptableOrUnknown(
          data['unread_weight']!,
          _unreadWeightMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_unreadWeightMeta);
    }
    if (data.containsKey('words')) {
      context.handle(
        _wordsMeta,
        words.isAcceptableOrUnknown(data['words']!, _wordsMeta),
      );
    } else if (isInserting) {
      context.missing(_wordsMeta);
    }
    if (data.containsKey('marks')) {
      context.handle(
        _marksMeta,
        marks.isAcceptableOrUnknown(data['marks']!, _marksMeta),
      );
    } else if (isInserting) {
      context.missing(_marksMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SavedMessage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SavedMessage.fromRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      timeMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}time_ms'],
      )!,
      message: Messages.$convertermessage.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}message'],
        )!,
      ),
    );
  }

  @override
  Messages createAlias(String alias) {
    return Messages(attachedDatabase, alias);
  }

  static TypeConverter<ChatMessage?, String> $convertermessage = messageJson;
  @override
  bool get dontWriteConstraints => true;
}

class MessagesCompanion extends UpdateCompanion<SavedMessage> {
  final Value<int> id;
  final Value<int> chat;
  final Value<int> timeMs;
  final Value<String?> msgid;
  final Value<ChatMessage?> message;
  final Value<int> unreadWeight;
  final Value<String> words;
  final Value<String> marks;
  const MessagesCompanion({
    this.id = const Value.absent(),
    this.chat = const Value.absent(),
    this.timeMs = const Value.absent(),
    this.msgid = const Value.absent(),
    this.message = const Value.absent(),
    this.unreadWeight = const Value.absent(),
    this.words = const Value.absent(),
    this.marks = const Value.absent(),
  });
  MessagesCompanion.insert({
    this.id = const Value.absent(),
    required int chat,
    required int timeMs,
    this.msgid = const Value.absent(),
    required ChatMessage? message,
    required int unreadWeight,
    required String words,
    required String marks,
  }) : chat = Value(chat),
       timeMs = Value(timeMs),
       message = Value(message),
       unreadWeight = Value(unreadWeight),
       words = Value(words),
       marks = Value(marks);
  static Insertable<SavedMessage> custom({
    Expression<int>? id,
    Expression<int>? chat,
    Expression<int>? timeMs,
    Expression<String>? msgid,
    Expression<String>? message,
    Expression<int>? unreadWeight,
    Expression<String>? words,
    Expression<String>? marks,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chat != null) 'chat': chat,
      if (timeMs != null) 'time_ms': timeMs,
      if (msgid != null) 'msgid': msgid,
      if (message != null) 'message': message,
      if (unreadWeight != null) 'unread_weight': unreadWeight,
      if (words != null) 'words': words,
      if (marks != null) 'marks': marks,
    });
  }

  MessagesCompanion copyWith({
    Value<int>? id,
    Value<int>? chat,
    Value<int>? timeMs,
    Value<String?>? msgid,
    Value<ChatMessage?>? message,
    Value<int>? unreadWeight,
    Value<String>? words,
    Value<String>? marks,
  }) {
    return MessagesCompanion(
      id: id ?? this.id,
      chat: chat ?? this.chat,
      timeMs: timeMs ?? this.timeMs,
      msgid: msgid ?? this.msgid,
      message: message ?? this.message,
      unreadWeight: unreadWeight ?? this.unreadWeight,
      words: words ?? this.words,
      marks: marks ?? this.marks,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (timeMs.present) {
      map['time_ms'] = Variable<int>(timeMs.value);
    }
    if (msgid.present) {
      map['msgid'] = Variable<String>(msgid.value);
    }
    if (message.present) {
      map['message'] = Variable<String>(
        Messages.$convertermessage.toSql(message.value),
      );
    }
    if (unreadWeight.present) {
      map['unread_weight'] = Variable<int>(unreadWeight.value);
    }
    if (words.present) {
      map['words'] = Variable<String>(words.value);
    }
    if (marks.present) {
      map['marks'] = Variable<String>(marks.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('id: $id, ')
          ..write('chat: $chat, ')
          ..write('timeMs: $timeMs, ')
          ..write('msgid: $msgid, ')
          ..write('message: $message, ')
          ..write('unreadWeight: $unreadWeight, ')
          ..write('words: $words, ')
          ..write('marks: $marks')
          ..write(')'))
        .toString();
  }
}

class MessageIndex extends Table
    with
        TableInfo<MessageIndex, MessageIndexData>,
        VirtualTableInfo<MessageIndex, MessageIndexData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  MessageIndex(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _wordsMeta = const VerificationMeta('words');
  late final GeneratedColumn<String> words = GeneratedColumn<String>(
    'words',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _marksMeta = const VerificationMeta('marks');
  late final GeneratedColumn<String> marks = GeneratedColumn<String>(
    'marks',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [words, marks];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'message_index';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageIndexData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('words')) {
      context.handle(
        _wordsMeta,
        words.isAcceptableOrUnknown(data['words']!, _wordsMeta),
      );
    }
    if (data.containsKey('marks')) {
      context.handle(
        _marksMeta,
        marks.isAcceptableOrUnknown(data['marks']!, _marksMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  MessageIndexData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageIndexData(
      words: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}words'],
      ),
      marks: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}marks'],
      ),
    );
  }

  @override
  MessageIndex createAlias(String alias) {
    return MessageIndex(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(words, marks, content=\'messages\', content_rowid=\'id\', columnsize=0, tokenize=\'unicode61 remove_diacritics 2\')';
}

class MessageIndexData extends DataClass
    implements Insertable<MessageIndexData> {
  final String? words;
  final String? marks;
  const MessageIndexData({this.words, this.marks});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (!nullToAbsent || words != null) {
      map['words'] = Variable<String>(words);
    }
    if (!nullToAbsent || marks != null) {
      map['marks'] = Variable<String>(marks);
    }
    return map;
  }

  MessageIndexCompanion toCompanion(bool nullToAbsent) {
    return MessageIndexCompanion(
      words: words == null && nullToAbsent
          ? const Value.absent()
          : Value(words),
      marks: marks == null && nullToAbsent
          ? const Value.absent()
          : Value(marks),
    );
  }

  factory MessageIndexData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageIndexData(
      words: serializer.fromJson<String?>(json['words']),
      marks: serializer.fromJson<String?>(json['marks']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'words': serializer.toJson<String?>(words),
      'marks': serializer.toJson<String?>(marks),
    };
  }

  MessageIndexData copyWith({
    Value<String?> words = const Value.absent(),
    Value<String?> marks = const Value.absent(),
  }) => MessageIndexData(
    words: words.present ? words.value : this.words,
    marks: marks.present ? marks.value : this.marks,
  );
  MessageIndexData copyWithCompanion(MessageIndexCompanion data) {
    return MessageIndexData(
      words: data.words.present ? data.words.value : this.words,
      marks: data.marks.present ? data.marks.value : this.marks,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageIndexData(')
          ..write('words: $words, ')
          ..write('marks: $marks')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(words, marks);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageIndexData &&
          other.words == this.words &&
          other.marks == this.marks);
}

class MessageIndexCompanion extends UpdateCompanion<MessageIndexData> {
  final Value<String?> words;
  final Value<String?> marks;
  final Value<int> rowid;
  const MessageIndexCompanion({
    this.words = const Value.absent(),
    this.marks = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessageIndexCompanion.insert({
    this.words = const Value.absent(),
    this.marks = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<MessageIndexData> custom({
    Expression<String>? words,
    Expression<String>? marks,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (words != null) 'words': words,
      if (marks != null) 'marks': marks,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessageIndexCompanion copyWith({
    Value<String?>? words,
    Value<String?>? marks,
    Value<int>? rowid,
  }) {
    return MessageIndexCompanion(
      words: words ?? this.words,
      marks: marks ?? this.marks,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (words.present) {
      map['words'] = Variable<String>(words.value);
    }
    if (marks.present) {
      map['marks'] = Variable<String>(marks.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessageIndexCompanion(')
          ..write('words: $words, ')
          ..write('marks: $marks, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class WaitingEdits extends Table with TableInfo<WaitingEdits, WaitingEdit> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  WaitingEdits(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY AUTOINCREMENT',
  );
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _msgidMeta = const VerificationMeta('msgid');
  late final GeneratedColumn<String> msgid = GeneratedColumn<String>(
    'msgid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  late final GeneratedColumnWithTypeConverter<MessageEdit, String> edit =
      GeneratedColumn<String>(
        'edit',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: 'NOT NULL',
      ).withConverter<MessageEdit>(WaitingEdits.$converteredit);
  static const VerificationMeta _isRedactionMeta = const VerificationMeta(
    'isRedaction',
  );
  late final GeneratedColumn<bool> isRedaction = GeneratedColumn<bool>(
    'is_redaction',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, chat, msgid, edit, isRedaction];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'waiting_edits';
  @override
  VerificationContext validateIntegrity(
    Insertable<WaitingEdit> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    if (data.containsKey('msgid')) {
      context.handle(
        _msgidMeta,
        msgid.isAcceptableOrUnknown(data['msgid']!, _msgidMeta),
      );
    } else if (isInserting) {
      context.missing(_msgidMeta);
    }
    if (data.containsKey('is_redaction')) {
      context.handle(
        _isRedactionMeta,
        isRedaction.isAcceptableOrUnknown(
          data['is_redaction']!,
          _isRedactionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_isRedactionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WaitingEdit map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WaitingEdit(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      chat: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat'],
      )!,
      msgid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}msgid'],
      )!,
      edit: WaitingEdits.$converteredit.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}edit'],
        )!,
      ),
      isRedaction: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_redaction'],
      )!,
    );
  }

  @override
  WaitingEdits createAlias(String alias) {
    return WaitingEdits(attachedDatabase, alias);
  }

  static TypeConverter<MessageEdit, String> $converteredit = editJson;
  @override
  bool get dontWriteConstraints => true;
}

class WaitingEdit extends DataClass implements Insertable<WaitingEdit> {
  final int id;
  final int chat;
  final String msgid;
  final MessageEdit edit;
  final bool isRedaction;
  const WaitingEdit({
    required this.id,
    required this.chat,
    required this.msgid,
    required this.edit,
    required this.isRedaction,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['chat'] = Variable<int>(chat);
    map['msgid'] = Variable<String>(msgid);
    {
      map['edit'] = Variable<String>(WaitingEdits.$converteredit.toSql(edit));
    }
    map['is_redaction'] = Variable<bool>(isRedaction);
    return map;
  }

  WaitingEditsCompanion toCompanion(bool nullToAbsent) {
    return WaitingEditsCompanion(
      id: Value(id),
      chat: Value(chat),
      msgid: Value(msgid),
      edit: Value(edit),
      isRedaction: Value(isRedaction),
    );
  }

  factory WaitingEdit.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WaitingEdit(
      id: serializer.fromJson<int>(json['id']),
      chat: serializer.fromJson<int>(json['chat']),
      msgid: serializer.fromJson<String>(json['msgid']),
      edit: serializer.fromJson<MessageEdit>(json['edit']),
      isRedaction: serializer.fromJson<bool>(json['is_redaction']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'chat': serializer.toJson<int>(chat),
      'msgid': serializer.toJson<String>(msgid),
      'edit': serializer.toJson<MessageEdit>(edit),
      'is_redaction': serializer.toJson<bool>(isRedaction),
    };
  }

  WaitingEdit copyWith({
    int? id,
    int? chat,
    String? msgid,
    MessageEdit? edit,
    bool? isRedaction,
  }) => WaitingEdit(
    id: id ?? this.id,
    chat: chat ?? this.chat,
    msgid: msgid ?? this.msgid,
    edit: edit ?? this.edit,
    isRedaction: isRedaction ?? this.isRedaction,
  );
  WaitingEdit copyWithCompanion(WaitingEditsCompanion data) {
    return WaitingEdit(
      id: data.id.present ? data.id.value : this.id,
      chat: data.chat.present ? data.chat.value : this.chat,
      msgid: data.msgid.present ? data.msgid.value : this.msgid,
      edit: data.edit.present ? data.edit.value : this.edit,
      isRedaction: data.isRedaction.present
          ? data.isRedaction.value
          : this.isRedaction,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WaitingEdit(')
          ..write('id: $id, ')
          ..write('chat: $chat, ')
          ..write('msgid: $msgid, ')
          ..write('edit: $edit, ')
          ..write('isRedaction: $isRedaction')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, chat, msgid, edit, isRedaction);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaitingEdit &&
          other.id == this.id &&
          other.chat == this.chat &&
          other.msgid == this.msgid &&
          other.edit == this.edit &&
          other.isRedaction == this.isRedaction);
}

class WaitingEditsCompanion extends UpdateCompanion<WaitingEdit> {
  final Value<int> id;
  final Value<int> chat;
  final Value<String> msgid;
  final Value<MessageEdit> edit;
  final Value<bool> isRedaction;
  const WaitingEditsCompanion({
    this.id = const Value.absent(),
    this.chat = const Value.absent(),
    this.msgid = const Value.absent(),
    this.edit = const Value.absent(),
    this.isRedaction = const Value.absent(),
  });
  WaitingEditsCompanion.insert({
    this.id = const Value.absent(),
    required int chat,
    required String msgid,
    required MessageEdit edit,
    required bool isRedaction,
  }) : chat = Value(chat),
       msgid = Value(msgid),
       edit = Value(edit),
       isRedaction = Value(isRedaction);
  static Insertable<WaitingEdit> custom({
    Expression<int>? id,
    Expression<int>? chat,
    Expression<String>? msgid,
    Expression<String>? edit,
    Expression<bool>? isRedaction,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chat != null) 'chat': chat,
      if (msgid != null) 'msgid': msgid,
      if (edit != null) 'edit': edit,
      if (isRedaction != null) 'is_redaction': isRedaction,
    });
  }

  WaitingEditsCompanion copyWith({
    Value<int>? id,
    Value<int>? chat,
    Value<String>? msgid,
    Value<MessageEdit>? edit,
    Value<bool>? isRedaction,
  }) {
    return WaitingEditsCompanion(
      id: id ?? this.id,
      chat: chat ?? this.chat,
      msgid: msgid ?? this.msgid,
      edit: edit ?? this.edit,
      isRedaction: isRedaction ?? this.isRedaction,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (msgid.present) {
      map['msgid'] = Variable<String>(msgid.value);
    }
    if (edit.present) {
      map['edit'] = Variable<String>(
        WaitingEdits.$converteredit.toSql(edit.value),
      );
    }
    if (isRedaction.present) {
      map['is_redaction'] = Variable<bool>(isRedaction.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WaitingEditsCompanion(')
          ..write('id: $id, ')
          ..write('chat: $chat, ')
          ..write('msgid: $msgid, ')
          ..write('edit: $edit, ')
          ..write('isRedaction: $isRedaction')
          ..write(')'))
        .toString();
  }
}

class Gaps extends Table with TableInfo<Gaps, HistoryGap> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Gaps(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _afterMsMeta = const VerificationMeta(
    'afterMs',
  );
  late final GeneratedColumn<int> afterMs = GeneratedColumn<int>(
    'after_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _beforeMsMeta = const VerificationMeta(
    'beforeMs',
  );
  late final GeneratedColumn<int> beforeMs = GeneratedColumn<int>(
    'before_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _isLostMeta = const VerificationMeta('isLost');
  late final GeneratedColumn<bool> isLost = GeneratedColumn<bool>(
    'is_lost',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [chat, afterMs, beforeMs, isLost];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'gaps';
  @override
  VerificationContext validateIntegrity(
    Insertable<HistoryGap> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    if (data.containsKey('after_ms')) {
      context.handle(
        _afterMsMeta,
        afterMs.isAcceptableOrUnknown(data['after_ms']!, _afterMsMeta),
      );
    } else if (isInserting) {
      context.missing(_afterMsMeta);
    }
    if (data.containsKey('before_ms')) {
      context.handle(
        _beforeMsMeta,
        beforeMs.isAcceptableOrUnknown(data['before_ms']!, _beforeMsMeta),
      );
    } else if (isInserting) {
      context.missing(_beforeMsMeta);
    }
    if (data.containsKey('is_lost')) {
      context.handle(
        _isLostMeta,
        isLost.isAcceptableOrUnknown(data['is_lost']!, _isLostMeta),
      );
    } else if (isInserting) {
      context.missing(_isLostMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {chat, afterMs};
  @override
  HistoryGap map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HistoryGap(
      attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}after_ms'],
      )!,
      attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}before_ms'],
      )!,
      isLost: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_lost'],
      )!,
    );
  }

  @override
  Gaps createAlias(String alias) {
    return Gaps(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY (chat, after_ms)'];
  @override
  bool get dontWriteConstraints => true;
}

class GapsCompanion extends UpdateCompanion<HistoryGap> {
  final Value<int> chat;
  final Value<int> afterMs;
  final Value<int> beforeMs;
  final Value<bool> isLost;
  final Value<int> rowid;
  const GapsCompanion({
    this.chat = const Value.absent(),
    this.afterMs = const Value.absent(),
    this.beforeMs = const Value.absent(),
    this.isLost = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GapsCompanion.insert({
    required int chat,
    required int afterMs,
    required int beforeMs,
    required bool isLost,
    this.rowid = const Value.absent(),
  }) : chat = Value(chat),
       afterMs = Value(afterMs),
       beforeMs = Value(beforeMs),
       isLost = Value(isLost);
  static Insertable<HistoryGap> custom({
    Expression<int>? chat,
    Expression<int>? afterMs,
    Expression<int>? beforeMs,
    Expression<bool>? isLost,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (chat != null) 'chat': chat,
      if (afterMs != null) 'after_ms': afterMs,
      if (beforeMs != null) 'before_ms': beforeMs,
      if (isLost != null) 'is_lost': isLost,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GapsCompanion copyWith({
    Value<int>? chat,
    Value<int>? afterMs,
    Value<int>? beforeMs,
    Value<bool>? isLost,
    Value<int>? rowid,
  }) {
    return GapsCompanion(
      chat: chat ?? this.chat,
      afterMs: afterMs ?? this.afterMs,
      beforeMs: beforeMs ?? this.beforeMs,
      isLost: isLost ?? this.isLost,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (afterMs.present) {
      map['after_ms'] = Variable<int>(afterMs.value);
    }
    if (beforeMs.present) {
      map['before_ms'] = Variable<int>(beforeMs.value);
    }
    if (isLost.present) {
      map['is_lost'] = Variable<bool>(isLost.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GapsCompanion(')
          ..write('chat: $chat, ')
          ..write('afterMs: $afterMs, ')
          ..write('beforeMs: $beforeMs, ')
          ..write('isLost: $isLost, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Sends extends Table with TableInfo<Sends, PendingSend> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Sends(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY',
  );
  static const VerificationMeta _chatMeta = const VerificationMeta('chat');
  late final GeneratedColumn<int> chat = GeneratedColumn<int>(
    'chat',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES chats(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _timeMsMeta = const VerificationMeta('timeMs');
  late final GeneratedColumn<int> timeMs = GeneratedColumn<int>(
    'time_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  late final GeneratedColumnWithTypeConverter<Command, String> command =
      GeneratedColumn<String>(
        'command',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: 'NOT NULL',
      ).withConverter<Command>(Sends.$convertercommand);
  static const VerificationMeta _failureMeta = const VerificationMeta(
    'failure',
  );
  late final GeneratedColumn<String> failure = GeneratedColumn<String>(
    'failure',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _isPrivateMeta = const VerificationMeta(
    'isPrivate',
  );
  late final GeneratedColumn<bool> isPrivate = GeneratedColumn<bool>(
    'is_private',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    chat,
    timeMs,
    command,
    failure,
    isPrivate,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sends';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingSend> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('chat')) {
      context.handle(
        _chatMeta,
        chat.isAcceptableOrUnknown(data['chat']!, _chatMeta),
      );
    } else if (isInserting) {
      context.missing(_chatMeta);
    }
    if (data.containsKey('time_ms')) {
      context.handle(
        _timeMsMeta,
        timeMs.isAcceptableOrUnknown(data['time_ms']!, _timeMsMeta),
      );
    } else if (isInserting) {
      context.missing(_timeMsMeta);
    }
    if (data.containsKey('failure')) {
      context.handle(
        _failureMeta,
        failure.isAcceptableOrUnknown(data['failure']!, _failureMeta),
      );
    }
    if (data.containsKey('is_private')) {
      context.handle(
        _isPrivateMeta,
        isPrivate.isAcceptableOrUnknown(data['is_private']!, _isPrivateMeta),
      );
    } else if (isInserting) {
      context.missing(_isPrivateMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PendingSend map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingSend(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      chat: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chat'],
      )!,
      timeMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}time_ms'],
      )!,
      command: Sends.$convertercommand.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}command'],
        )!,
      ),
      failure: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}failure'],
      ),
      isPrivate: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_private'],
      )!,
    );
  }

  @override
  Sends createAlias(String alias) {
    return Sends(attachedDatabase, alias);
  }

  static TypeConverter<Command, String> $convertercommand = commandJson;
  @override
  bool get dontWriteConstraints => true;
}

class PendingSend extends DataClass implements Insertable<PendingSend> {
  final int id;
  final int chat;
  final int timeMs;
  final Command command;
  final String? failure;
  final bool isPrivate;
  const PendingSend({
    required this.id,
    required this.chat,
    required this.timeMs,
    required this.command,
    this.failure,
    required this.isPrivate,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['chat'] = Variable<int>(chat);
    map['time_ms'] = Variable<int>(timeMs);
    {
      map['command'] = Variable<String>(Sends.$convertercommand.toSql(command));
    }
    if (!nullToAbsent || failure != null) {
      map['failure'] = Variable<String>(failure);
    }
    map['is_private'] = Variable<bool>(isPrivate);
    return map;
  }

  SendsCompanion toCompanion(bool nullToAbsent) {
    return SendsCompanion(
      id: Value(id),
      chat: Value(chat),
      timeMs: Value(timeMs),
      command: Value(command),
      failure: failure == null && nullToAbsent
          ? const Value.absent()
          : Value(failure),
      isPrivate: Value(isPrivate),
    );
  }

  factory PendingSend.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingSend(
      id: serializer.fromJson<int>(json['id']),
      chat: serializer.fromJson<int>(json['chat']),
      timeMs: serializer.fromJson<int>(json['time_ms']),
      command: serializer.fromJson<Command>(json['command']),
      failure: serializer.fromJson<String?>(json['failure']),
      isPrivate: serializer.fromJson<bool>(json['is_private']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'chat': serializer.toJson<int>(chat),
      'time_ms': serializer.toJson<int>(timeMs),
      'command': serializer.toJson<Command>(command),
      'failure': serializer.toJson<String?>(failure),
      'is_private': serializer.toJson<bool>(isPrivate),
    };
  }

  PendingSend copyWith({
    int? id,
    int? chat,
    int? timeMs,
    Command? command,
    Value<String?> failure = const Value.absent(),
    bool? isPrivate,
  }) => PendingSend(
    id: id ?? this.id,
    chat: chat ?? this.chat,
    timeMs: timeMs ?? this.timeMs,
    command: command ?? this.command,
    failure: failure.present ? failure.value : this.failure,
    isPrivate: isPrivate ?? this.isPrivate,
  );
  PendingSend copyWithCompanion(SendsCompanion data) {
    return PendingSend(
      id: data.id.present ? data.id.value : this.id,
      chat: data.chat.present ? data.chat.value : this.chat,
      timeMs: data.timeMs.present ? data.timeMs.value : this.timeMs,
      command: data.command.present ? data.command.value : this.command,
      failure: data.failure.present ? data.failure.value : this.failure,
      isPrivate: data.isPrivate.present ? data.isPrivate.value : this.isPrivate,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingSend(')
          ..write('id: $id, ')
          ..write('chat: $chat, ')
          ..write('timeMs: $timeMs, ')
          ..write('command: $command, ')
          ..write('failure: $failure, ')
          ..write('isPrivate: $isPrivate')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, chat, timeMs, command, failure, isPrivate);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingSend &&
          other.id == this.id &&
          other.chat == this.chat &&
          other.timeMs == this.timeMs &&
          other.command == this.command &&
          other.failure == this.failure &&
          other.isPrivate == this.isPrivate);
}

class SendsCompanion extends UpdateCompanion<PendingSend> {
  final Value<int> id;
  final Value<int> chat;
  final Value<int> timeMs;
  final Value<Command> command;
  final Value<String?> failure;
  final Value<bool> isPrivate;
  const SendsCompanion({
    this.id = const Value.absent(),
    this.chat = const Value.absent(),
    this.timeMs = const Value.absent(),
    this.command = const Value.absent(),
    this.failure = const Value.absent(),
    this.isPrivate = const Value.absent(),
  });
  SendsCompanion.insert({
    this.id = const Value.absent(),
    required int chat,
    required int timeMs,
    required Command command,
    this.failure = const Value.absent(),
    required bool isPrivate,
  }) : chat = Value(chat),
       timeMs = Value(timeMs),
       command = Value(command),
       isPrivate = Value(isPrivate);
  static Insertable<PendingSend> custom({
    Expression<int>? id,
    Expression<int>? chat,
    Expression<int>? timeMs,
    Expression<String>? command,
    Expression<String>? failure,
    Expression<bool>? isPrivate,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chat != null) 'chat': chat,
      if (timeMs != null) 'time_ms': timeMs,
      if (command != null) 'command': command,
      if (failure != null) 'failure': failure,
      if (isPrivate != null) 'is_private': isPrivate,
    });
  }

  SendsCompanion copyWith({
    Value<int>? id,
    Value<int>? chat,
    Value<int>? timeMs,
    Value<Command>? command,
    Value<String?>? failure,
    Value<bool>? isPrivate,
  }) {
    return SendsCompanion(
      id: id ?? this.id,
      chat: chat ?? this.chat,
      timeMs: timeMs ?? this.timeMs,
      command: command ?? this.command,
      failure: failure ?? this.failure,
      isPrivate: isPrivate ?? this.isPrivate,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (chat.present) {
      map['chat'] = Variable<int>(chat.value);
    }
    if (timeMs.present) {
      map['time_ms'] = Variable<int>(timeMs.value);
    }
    if (command.present) {
      map['command'] = Variable<String>(
        Sends.$convertercommand.toSql(command.value),
      );
    }
    if (failure.present) {
      map['failure'] = Variable<String>(failure.value);
    }
    if (isPrivate.present) {
      map['is_private'] = Variable<bool>(isPrivate.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SendsCompanion(')
          ..write('id: $id, ')
          ..write('chat: $chat, ')
          ..write('timeMs: $timeMs, ')
          ..write('command: $command, ')
          ..write('failure: $failure, ')
          ..write('isPrivate: $isPrivate')
          ..write(')'))
        .toString();
  }
}

class MarkedByTable extends Table with TableInfo<MarkedByTable, MarkedBy> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  MarkedByTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _networkMeta = const VerificationMeta(
    'network',
  );
  late final GeneratedColumn<int> network = GeneratedColumn<int>(
    'network',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints:
        'NOT NULL PRIMARY KEY REFERENCES networks(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _ignoredMeta = const VerificationMeta(
    'ignored',
  );
  late final GeneratedColumn<String> ignored = GeneratedColumn<String>(
    'ignored',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _wordsMeta = const VerificationMeta('words');
  late final GeneratedColumn<String> words = GeneratedColumn<String>(
    'words',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [network, ignored, words];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'marked_by';
  @override
  VerificationContext validateIntegrity(
    Insertable<MarkedBy> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('network')) {
      context.handle(
        _networkMeta,
        network.isAcceptableOrUnknown(data['network']!, _networkMeta),
      );
    }
    if (data.containsKey('ignored')) {
      context.handle(
        _ignoredMeta,
        ignored.isAcceptableOrUnknown(data['ignored']!, _ignoredMeta),
      );
    } else if (isInserting) {
      context.missing(_ignoredMeta);
    }
    if (data.containsKey('words')) {
      context.handle(
        _wordsMeta,
        words.isAcceptableOrUnknown(data['words']!, _wordsMeta),
      );
    } else if (isInserting) {
      context.missing(_wordsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {network};
  @override
  MarkedBy map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MarkedBy(
      network: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}network'],
      )!,
      ignored: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ignored'],
      )!,
      words: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}words'],
      )!,
    );
  }

  @override
  MarkedByTable createAlias(String alias) {
    return MarkedByTable(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
}

class MarkedBy extends DataClass implements Insertable<MarkedBy> {
  final int network;
  final String ignored;
  final String words;
  const MarkedBy({
    required this.network,
    required this.ignored,
    required this.words,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['network'] = Variable<int>(network);
    map['ignored'] = Variable<String>(ignored);
    map['words'] = Variable<String>(words);
    return map;
  }

  MarkedByCompanion toCompanion(bool nullToAbsent) {
    return MarkedByCompanion(
      network: Value(network),
      ignored: Value(ignored),
      words: Value(words),
    );
  }

  factory MarkedBy.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MarkedBy(
      network: serializer.fromJson<int>(json['network']),
      ignored: serializer.fromJson<String>(json['ignored']),
      words: serializer.fromJson<String>(json['words']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'network': serializer.toJson<int>(network),
      'ignored': serializer.toJson<String>(ignored),
      'words': serializer.toJson<String>(words),
    };
  }

  MarkedBy copyWith({int? network, String? ignored, String? words}) => MarkedBy(
    network: network ?? this.network,
    ignored: ignored ?? this.ignored,
    words: words ?? this.words,
  );
  MarkedBy copyWithCompanion(MarkedByCompanion data) {
    return MarkedBy(
      network: data.network.present ? data.network.value : this.network,
      ignored: data.ignored.present ? data.ignored.value : this.ignored,
      words: data.words.present ? data.words.value : this.words,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MarkedBy(')
          ..write('network: $network, ')
          ..write('ignored: $ignored, ')
          ..write('words: $words')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(network, ignored, words);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MarkedBy &&
          other.network == this.network &&
          other.ignored == this.ignored &&
          other.words == this.words);
}

class MarkedByCompanion extends UpdateCompanion<MarkedBy> {
  final Value<int> network;
  final Value<String> ignored;
  final Value<String> words;
  const MarkedByCompanion({
    this.network = const Value.absent(),
    this.ignored = const Value.absent(),
    this.words = const Value.absent(),
  });
  MarkedByCompanion.insert({
    this.network = const Value.absent(),
    required String ignored,
    required String words,
  }) : ignored = Value(ignored),
       words = Value(words);
  static Insertable<MarkedBy> custom({
    Expression<int>? network,
    Expression<String>? ignored,
    Expression<String>? words,
  }) {
    return RawValuesInsertable({
      if (network != null) 'network': network,
      if (ignored != null) 'ignored': ignored,
      if (words != null) 'words': words,
    });
  }

  MarkedByCompanion copyWith({
    Value<int>? network,
    Value<String>? ignored,
    Value<String>? words,
  }) {
    return MarkedByCompanion(
      network: network ?? this.network,
      ignored: ignored ?? this.ignored,
      words: words ?? this.words,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (network.present) {
      map['network'] = Variable<int>(network.value);
    }
    if (ignored.present) {
      map['ignored'] = Variable<String>(ignored.value);
    }
    if (words.present) {
      map['words'] = Variable<String>(words.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MarkedByCompanion(')
          ..write('network: $network, ')
          ..write('ignored: $ignored, ')
          ..write('words: $words')
          ..write(')'))
        .toString();
  }
}

abstract class _$HistoryDatabase extends GeneratedDatabase {
  _$HistoryDatabase(QueryExecutor e) : super(e);
  late final Networks networks = Networks(this);
  late final Chats chats = Chats(this);
  late final Messages messages = Messages(this);
  late final Index messagesByPlace = Index(
    'messages_by_place',
    'CREATE INDEX IF NOT EXISTS messages_by_place ON messages (chat, time_ms)',
  );
  late final Index messagesByTime = Index(
    'messages_by_time',
    'CREATE INDEX IF NOT EXISTS messages_by_time ON messages (time_ms)',
  );
  late final Index messagesByMsgid = Index(
    'messages_by_msgid',
    'CREATE UNIQUE INDEX IF NOT EXISTS messages_by_msgid ON messages (chat, msgid) WHERE msgid IS NOT NULL',
  );
  late final Index messagesUnread = Index(
    'messages_unread',
    'CREATE INDEX IF NOT EXISTS messages_unread ON messages (chat, time_ms, unread_weight) WHERE unread_weight > 0',
  );
  late final MessageIndex messageIndex = MessageIndex(this);
  late final Trigger indexAddedMessage = Trigger(
    'CREATE TRIGGER IF NOT EXISTS index_added_message AFTER INSERT ON messages WHEN new.marks <> \'\' BEGIN INSERT INTO message_index ("rowid", words, marks) VALUES (new.id, new.words, new.marks); END',
    'index_added_message',
  );
  late final Trigger unindexRemovedMessage = Trigger(
    'CREATE TRIGGER IF NOT EXISTS unindex_removed_message AFTER DELETE ON messages WHEN old.marks <> \'\' BEGIN INSERT INTO message_index (message_index, "rowid", words, marks) VALUES (\'delete\', old.id, old.words, old.marks); END',
    'unindex_removed_message',
  );
  late final Trigger unindexRedactedMessage = Trigger(
    'CREATE TRIGGER IF NOT EXISTS unindex_redacted_message AFTER UPDATE OF words, marks ON messages WHEN old.marks <> \'\' AND new.marks = \'\' BEGIN INSERT INTO message_index (message_index, "rowid", words, marks) VALUES (\'delete\', old.id, old.words, old.marks); END',
    'unindex_redacted_message',
  );
  late final WaitingEdits waitingEdits = WaitingEdits(this);
  late final Index waitingEditsByMsgid = Index(
    'waiting_edits_by_msgid',
    'CREATE INDEX IF NOT EXISTS waiting_edits_by_msgid ON waiting_edits (chat, msgid)',
  );
  late final Gaps gaps = Gaps(this);
  late final Sends sends = Sends(this);
  late final Index sendsByChat = Index(
    'sends_by_chat',
    'CREATE INDEX IF NOT EXISTS sends_by_chat ON sends (chat)',
  );
  late final MarkedByTable markedBy = MarkedByTable(this);
  Selectable<MarkedBy> markedByRules(int network) {
    return customSelect(
      'SELECT * FROM marked_by WHERE network = ?1',
      variables: [Variable<int>(network)],
      readsFrom: {this.markedBy},
    ).asyncMap(this.markedBy.mapFromRow);
  }

  Future<int> saveMarkedBy(int network, String ignored, String words) {
    return customInsert(
      'INSERT OR REPLACE INTO marked_by (network, ignored, words) VALUES (?1, ?2, ?3)',
      variables: [
        Variable<int>(network),
        Variable<String>(ignored),
        Variable<String>(words),
      ],
      updates: {this.markedBy},
    );
  }

  Future<int> forgetMarkedBy(int network) {
    return customUpdate(
      'DELETE FROM marked_by WHERE network = ?1',
      variables: [Variable<int>(network)],
      updates: {this.markedBy},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> addNetworkRow(
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customInsert(
      'INSERT OR IGNORE INTO networks (address, login, bouncer_network) VALUES (?1, ?2, ?3)',
      variables: [
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      updates: {this.networks},
    );
  }

  Selectable<int> networkId(
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customSelect(
      'SELECT id FROM networks WHERE address = ?1 AND login = ?2 AND bouncer_network = ?3',
      variables: [
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      readsFrom: {this.networks},
    ).map((QueryRow row) => row.read<int>('id'));
  }

  Selectable<int?> caughtUpMs(
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customSelect(
      'SELECT caught_up_ms FROM networks WHERE address = ?1 AND login = ?2 AND bouncer_network = ?3',
      variables: [
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      readsFrom: {this.networks},
    ).map((QueryRow row) => row.readNullable<int>('caught_up_ms'));
  }

  Future<int> saveCaughtUp(
    int? caughtUpMs,
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customUpdate(
      'UPDATE networks SET caught_up_ms = ?1 WHERE address = ?2 AND login = ?3 AND bouncer_network = ?4',
      variables: [
        Variable<int>(caughtUpMs),
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      updates: {this.networks},
      updateKind: UpdateKind.update,
    );
  }

  Future<int> forgetCaughtUp() {
    return customUpdate(
      'UPDATE networks SET caught_up_ms = NULL',
      variables: [],
      updates: {this.networks},
      updateKind: UpdateKind.update,
    );
  }

  Future<int> dropNetworkWithoutChats(
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customUpdate(
      'DELETE FROM networks WHERE address = ?1 AND login = ?2 AND bouncer_network = ?3 AND NOT EXISTS (SELECT 1 FROM chats WHERE network = networks.id)',
      variables: [
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      updates: {this.networks},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> moveHistory(
    String newAddress,
    String newLogin,
    String newBouncerNetwork,
    String address,
    String login,
    String bouncerNetwork,
  ) {
    return customUpdate(
      'UPDATE OR IGNORE networks SET address = ?1, login = ?2, bouncer_network = ?3, caught_up_ms = CASE WHEN login = ?2 THEN caught_up_ms ELSE 1 END WHERE address = ?4 AND login = ?5 AND bouncer_network = ?6',
      variables: [
        Variable<String>(newAddress),
        Variable<String>(newLogin),
        Variable<String>(newBouncerNetwork),
        Variable<String>(address),
        Variable<String>(login),
        Variable<String>(bouncerNetwork),
      ],
      updates: {this.networks},
      updateKind: UpdateKind.update,
    );
  }

  Future<int> dropNetworkRow(int network) {
    return customUpdate(
      'DELETE FROM networks WHERE id = ?1',
      variables: [Variable<int>(network)],
      updates: {this.networks},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> addChat(int network, String target) {
    return customInsert(
      'INSERT OR IGNORE INTO chats (network, target) VALUES (?1, ?2)',
      variables: [Variable<int>(network), Variable<String>(target)],
      updates: {this.chats},
    );
  }

  Selectable<ChatRow> chatRow(int network, String target) {
    return customSelect(
      'SELECT * FROM chats WHERE network = ?1 AND target = ?2',
      variables: [Variable<int>(network), Variable<String>(target)],
      readsFrom: {this.chats},
    ).asyncMap(this.chats.mapFromRow);
  }

  Selectable<ChatRow> chatsOf(int network) {
    return customSelect(
      'SELECT * FROM chats WHERE network = ?1',
      variables: [Variable<int>(network)],
      readsFrom: {this.chats},
    ).asyncMap(this.chats.mapFromRow);
  }

  Selectable<ChatRow> chatFrom(int network, int id) {
    return customSelect(
      'SELECT * FROM chats WHERE network = ?1 AND id >= ?2 ORDER BY id LIMIT 1',
      variables: [Variable<int>(network), Variable<int>(id)],
      readsFrom: {this.chats},
    ).asyncMap(this.chats.mapFromRow);
  }

  Future<int> markRead(int timeMs, int chat) {
    return customUpdate(
      'UPDATE chats SET read_ms = max(coalesce(read_ms, 0), ?1) WHERE id = ?2',
      variables: [Variable<int>(timeMs), Variable<int>(chat)],
      updates: {this.chats},
      updateKind: UpdateKind.update,
    );
  }

  Selectable<ChatSummary> chatSummaries(int network) {
    return customSelect(
      'SELECT chats.target, chats.read_ms, (SELECT max(time_ms) FROM messages WHERE messages.chat = chats.id) AS newest_ms, (SELECT count(*) FROM messages WHERE messages.chat = chats.id AND unread_weight > 0 AND time_ms > coalesce(chats.read_ms, 0)) AS unread, (SELECT count(*) FROM messages WHERE messages.chat = chats.id AND unread_weight > 0 AND time_ms > coalesce(chats.read_ms, 0) AND unread_weight > 1) AS mentions, (SELECT count(*) FROM messages WHERE messages.chat = chats.id AND unread_weight > 0 AND time_ms > coalesce(chats.read_ms, 0) AND unread_weight = 3) AS replies FROM chats WHERE network = ?1',
      variables: [Variable<int>(network)],
      readsFrom: {this.chats, this.messages},
    ).map(
      (QueryRow row) => ChatSummary(
        target: row.read<String>('target'),
        readMs: row.readNullable<int>('read_ms'),
        newestMs: row.readNullable<int>('newest_ms'),
        unread: row.read<int>('unread'),
        mentions: row.read<int>('mentions'),
        replies: row.read<int>('replies'),
      ),
    );
  }

  Selectable<SavedMessage> messagesWithIds(int chat, String msgids) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND msgid IN (SELECT value FROM json_each(?2))',
      variables: [Variable<int>(chat), Variable<String>(msgids)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> messagesAt(int chat, String times) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms IN (SELECT value FROM json_each(?2))',
      variables: [Variable<int>(chat), Variable<String>(times)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<int?> newestRowId() {
    return customSelect(
      'SELECT max(id) AS _c0 FROM messages',
      variables: [],
      readsFrom: {this.messages},
    ).map((QueryRow row) => row.readNullable<int>('_c0'));
  }

  Selectable<SavedMessage> messagesAddedAfter(int id, int chat) {
    return customSelect(
      'SELECT * FROM messages WHERE id > ?1 AND chat = ?2 ORDER BY time_ms, id',
      variables: [Variable<int>(id), Variable<int>(chat)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<bool> hasOwnMessage(int chat) {
    return customSelect(
      'SELECT EXISTS (SELECT 1 AS _c1 FROM messages WHERE chat = ?1 AND json_extract(message, \'\$.own\')) AS _c0',
      variables: [Variable<int>(chat)],
      readsFrom: {this.messages},
    ).map((QueryRow row) => row.read<bool>('_c0'));
  }

  Selectable<KnownRangeResult> knownRange(int chat) {
    return customSelect(
      'SELECT min(time_ms) AS oldest_ms, max(time_ms) AS newest_ms FROM messages WHERE chat = ?1',
      variables: [Variable<int>(chat)],
      readsFrom: {this.messages},
    ).map(
      (QueryRow row) => KnownRangeResult(
        oldestMs: row.readNullable<int>('oldest_ms'),
        newestMs: row.readNullable<int>('newest_ms'),
      ),
    );
  }

  Selectable<int> timesInGaps(int chat) {
    return customSelect(
      'SELECT DISTINCT time_ms FROM gaps CROSS JOIN messages ON messages.chat = gaps.chat AND time_ms > after_ms AND time_ms < before_ms WHERE gaps.chat = ?1 AND NOT is_lost',
      variables: [Variable<int>(chat)],
      readsFrom: {this.messages, this.gaps},
    ).map((QueryRow row) => row.read<int>('time_ms'));
  }

  Selectable<SavedMessage> olderMessages(
    int chat,
    int floorMs,
    int timeMs,
    int id,
    int limit,
  ) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms >= ?2 AND time_ms <= ?3 AND (time_ms < ?3 OR id < ?4) ORDER BY time_ms DESC, id DESC LIMIT ?5',
      variables: [
        Variable<int>(chat),
        Variable<int>(floorMs),
        Variable<int>(timeMs),
        Variable<int>(id),
        Variable<int>(limit),
      ],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> newerMessages(
    int chat,
    int timeMs,
    int ceilingMs,
    int id,
    int limit,
  ) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms >= ?2 AND time_ms <= ?3 AND (time_ms > ?2 OR id >= ?4) ORDER BY time_ms, id LIMIT ?5',
      variables: [
        Variable<int>(chat),
        Variable<int>(timeMs),
        Variable<int>(ceilingMs),
        Variable<int>(id),
        Variable<int>(limit),
      ],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SaidMessage> saidAfter(int chat, int timeMs, int id, int limit) {
    return customSelect(
      'SELECT id, time_ms, message, unread_weight, marks FROM messages WHERE chat = ?1 AND marks <> \'\' AND time_ms >= ?2 AND (time_ms > ?2 OR id > ?3) ORDER BY time_ms, id LIMIT ?4',
      variables: [
        Variable<int>(chat),
        Variable<int>(timeMs),
        Variable<int>(id),
        Variable<int>(limit),
      ],
      readsFrom: {this.messages},
    ).map(
      (QueryRow row) => SaidMessage(
        id: row.read<int>('id'),
        timeMs: row.read<int>('time_ms'),
        message: Messages.$convertermessage.fromSql(
          row.read<String>('message'),
        ),
        unreadWeight: row.read<int>('unread_weight'),
        marks: row.read<String>('marks'),
      ),
    );
  }

  Selectable<SavedMessage> newestMessage(int chat) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 ORDER BY time_ms DESC, id DESC LIMIT 1',
      variables: [Variable<int>(chat)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> messageWithId(int chat, String? msgid) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND msgid = ?2',
      variables: [Variable<int>(chat), Variable<String>(msgid)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> firstMessageFrom(int chat, int timeMs) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms >= ?2 ORDER BY time_ms, id LIMIT 1',
      variables: [Variable<int>(chat), Variable<int>(timeMs)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> firstUnreadAfter(int chat, int timeMs) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms > ?2 AND unread_weight > 0 ORDER BY time_ms, id LIMIT 1',
      variables: [Variable<int>(chat), Variable<int>(timeMs)],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<SavedMessage> unreadMessages(
    int chat,
    int timeMs,
    int weight,
    int limit,
  ) {
    return customSelect(
      'SELECT * FROM messages WHERE chat = ?1 AND time_ms > ?2 AND unread_weight > 0 AND unread_weight >= ?3 ORDER BY time_ms DESC, id DESC LIMIT ?4',
      variables: [
        Variable<int>(chat),
        Variable<int>(timeMs),
        Variable<int>(weight),
        Variable<int>(limit),
      ],
      readsFrom: {this.messages},
    ).asyncMap(this.messages.mapFromRow);
  }

  Selectable<MessagesPerDayResult> messagesPerDay(int chat) {
    return customSelect(
      'SELECT date(quarter * 900, \'unixepoch\', \'localtime\') AS day, sum(messages) AS messages, min(first_ms) AS first_ms, max(last_ms) AS last_ms FROM (SELECT time_ms / 900000 AS quarter, count(*) AS messages, min(time_ms) AS first_ms, max(time_ms) AS last_ms FROM messages WHERE chat = ?1 GROUP BY quarter) GROUP BY day ORDER BY day',
      variables: [Variable<int>(chat)],
      readsFrom: {this.messages},
    ).map(
      (QueryRow row) => MessagesPerDayResult(
        day: row.readNullable<String>('day'),
        messages: row.readNullable<int>('messages'),
        firstMs: row.readNullable<int>('first_ms'),
        lastMs: row.readNullable<int>('last_ms'),
      ),
    );
  }

  Selectable<MessagesPerTimeResult> messagesPerTime(
    int chat,
    int fromMs,
    int beforeMs,
  ) {
    return customSelect(
      'SELECT time_ms, count(*) AS messages FROM messages WHERE chat = ?1 AND time_ms >= ?2 AND time_ms < ?3 GROUP BY time_ms',
      variables: [
        Variable<int>(chat),
        Variable<int>(fromMs),
        Variable<int>(beforeMs),
      ],
      readsFrom: {this.messages},
    ).map(
      (QueryRow row) => MessagesPerTimeResult(
        timeMs: row.read<int>('time_ms'),
        messages: row.read<int>('messages'),
      ),
    );
  }

  Future<int> renameChat(String target, int chat) {
    return customUpdate(
      'UPDATE OR IGNORE chats SET target = ?1 WHERE id = ?2',
      variables: [Variable<String>(target), Variable<int>(chat)],
      updates: {this.chats},
      updateKind: UpdateKind.update,
    );
  }

  Selectable<int> messageCount() {
    return customSelect(
      'SELECT count(*) AS _c0 FROM messages',
      variables: [],
      readsFrom: {this.messages},
    ).map((QueryRow row) => row.read<int>('_c0'));
  }

  Selectable<int> timeOfMessage(int position) {
    return customSelect(
      'SELECT time_ms FROM messages ORDER BY time_ms LIMIT 1 OFFSET ?1',
      variables: [Variable<int>(position)],
      readsFrom: {this.messages},
    ).map((QueryRow row) => row.read<int>('time_ms'));
  }

  Selectable<WaitingEdit> waitingEditsFor(int chat, String msgids) {
    return customSelect(
      'SELECT * FROM waiting_edits WHERE chat = ?1 AND msgid IN (SELECT value FROM json_each(?2)) ORDER BY id',
      variables: [Variable<int>(chat), Variable<String>(msgids)],
      readsFrom: {this.waitingEdits},
    ).asyncMap(this.waitingEdits.mapFromRow);
  }

  Future<int> dropWaitingEdits(int chat, String msgids) {
    return customUpdate(
      'DELETE FROM waiting_edits WHERE chat = ?1 AND msgid IN (SELECT value FROM json_each(?2))',
      variables: [Variable<int>(chat), Variable<String>(msgids)],
      updates: {this.waitingEdits},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> keepNewestWaitingEdits(int chat, bool isRedaction, int kept) {
    return customUpdate(
      'DELETE FROM waiting_edits WHERE chat = ?1 AND is_redaction = ?2 AND id <= (SELECT id FROM waiting_edits WHERE chat = ?1 AND is_redaction = ?2 ORDER BY id DESC LIMIT 1 OFFSET ?3)',
      variables: [
        Variable<int>(chat),
        Variable<bool>(isRedaction),
        Variable<int>(kept),
      ],
      updates: {this.waitingEdits},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> dropWaitingEditsOf(int chat) {
    return customUpdate(
      'DELETE FROM waiting_edits WHERE chat = ?1',
      variables: [Variable<int>(chat)],
      updates: {this.waitingEdits},
      updateKind: UpdateKind.delete,
    );
  }

  Selectable<HistoryGap> gapsOf(int chat) {
    return customSelect(
      'SELECT * FROM gaps WHERE chat = ?1 ORDER BY after_ms',
      variables: [Variable<int>(chat)],
      readsFrom: {this.gaps},
    ).asyncMap(this.gaps.mapFromRow);
  }

  Future<int> dropGapsOf(int chat) {
    return customUpdate(
      'DELETE FROM gaps WHERE chat = ?1',
      variables: [Variable<int>(chat)],
      updates: {this.gaps},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> dropGapsBelowHistory() {
    return customUpdate(
      'DELETE FROM gaps WHERE before_ms <= coalesce((SELECT min(time_ms) FROM messages WHERE messages.chat = gaps.chat), before_ms)',
      variables: [],
      updates: {this.gaps},
      updateKind: UpdateKind.delete,
    );
  }

  Selectable<PendingSend> sendsOf(int chat) {
    return customSelect(
      'SELECT * FROM sends WHERE chat = ?1 ORDER BY time_ms, id',
      variables: [Variable<int>(chat)],
      readsFrom: {this.sends},
    ).asyncMap(this.sends.mapFromRow);
  }

  Future<int> failSend(String? failure, int id) {
    return customUpdate(
      'UPDATE sends SET failure = ?1 WHERE id = ?2',
      variables: [Variable<String>(failure), Variable<int>(id)],
      updates: {this.sends},
      updateKind: UpdateKind.update,
    );
  }

  Future<int> failUnfinishedSends(String? failure) {
    return customUpdate(
      'UPDATE sends SET failure = ?1 WHERE failure IS NULL',
      variables: [Variable<String>(failure)],
      updates: {this.sends},
      updateKind: UpdateKind.update,
    );
  }

  Future<int> removeSends(String ids) {
    return customUpdate(
      'DELETE FROM sends WHERE id IN (SELECT value FROM json_each(?1))',
      variables: [Variable<String>(ids)],
      updates: {this.sends},
      updateKind: UpdateKind.delete,
    );
  }

  Future<int> dropSendsOf(int chat) {
    return customUpdate(
      'DELETE FROM sends WHERE chat = ?1',
      variables: [Variable<int>(chat)],
      updates: {this.sends},
      updateKind: UpdateKind.delete,
    );
  }

  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    networks,
    chats,
    messages,
    messagesByPlace,
    messagesByTime,
    messagesByMsgid,
    messagesUnread,
    messageIndex,
    indexAddedMessage,
    unindexRemovedMessage,
    unindexRedactedMessage,
    waitingEdits,
    waitingEditsByMsgid,
    gaps,
    sends,
    sendsByChat,
    markedBy,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'networks',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chats', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chats',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('messages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'messages',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('message_index', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'messages',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('message_index', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'messages',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('message_index', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chats',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('waiting_edits', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chats',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('gaps', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chats',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('sends', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'networks',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('marked_by', kind: UpdateKind.delete)],
    ),
  ]);
}

class ChatSummary {
  final String target;
  final int? readMs;
  final int? newestMs;
  final int unread;
  final int mentions;
  final int replies;
  ChatSummary({
    required this.target,
    this.readMs,
    this.newestMs,
    required this.unread,
    required this.mentions,
    required this.replies,
  });
}

class KnownRangeResult {
  final int? oldestMs;
  final int? newestMs;
  KnownRangeResult({this.oldestMs, this.newestMs});
}

class SaidMessage {
  final int id;
  final int timeMs;
  final ChatMessage? message;
  final int unreadWeight;
  final String marks;
  SaidMessage({
    required this.id,
    required this.timeMs,
    required this.message,
    required this.unreadWeight,
    required this.marks,
  });
}

class MessagesPerDayResult {
  final String? day;
  final int? messages;
  final int? firstMs;
  final int? lastMs;
  MessagesPerDayResult({this.day, this.messages, this.firstMs, this.lastMs});
}

class MessagesPerTimeResult {
  final int timeMs;
  final int messages;
  MessagesPerTimeResult({required this.timeMs, required this.messages});
}
