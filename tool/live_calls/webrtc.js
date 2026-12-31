// Answers the calls of flutter_webrtc with the WebRTC of the browser.
// `emit` is a binding that the test adds before this runs.
const connections = new Map();
const tracks = new Map();
let lastId = 0;

const describeTrack = (track) =>
  track
    ? {
        id: track.id,
        label: track.label,
        kind: track.kind,
        enabled: track.enabled,
        settings: {},
      }
    : {};

const describeStream = (stream, ownerTag) => ({
  streamId: stream.id,
  ownerTag,
  audioTracks: stream.getAudioTracks().map(describeTrack),
  videoTracks: stream.getVideoTracks().map(describeTrack),
});

const describeSender = (own, sender) => {
  const found = [...own.senders].find(([, known]) => known === sender);
  const id = found ? found[0] : `sender${++lastId}`;
  own.senders.set(id, sender);
  const { encodings, codecs, headerExtensions, rtcp, transactionId } =
    sender.getParameters();
  return {
    senderId: id,
    ownsTrack: true,
    track: describeTrack(sender.track),
    rtpParameters: {
      transactionId,
      rtcp: { cname: rtcp?.cname ?? "", reducedSize: rtcp?.reducedSize ?? false },
      headerExtensions: headerExtensions.map((it) => ({ ...it, encrypted: false })),
      codecs: codecs.map((it) => ({
        payloadType: it.payloadType,
        name: it.mimeType.split("/")[1],
        kind: it.mimeType.split("/")[0],
        clockRate: it.clockRate,
        numChannels: it.channels ?? 1,
        parameters: {},
      })),
      // A whole number would reach the plugin as another type.
      encodings: encodings.map(({ active }) => ({ active: active ?? true })),
    },
  };
};

const describeReceiver = (receiver) => ({
  receiverId: receiver.track.id,
  track: describeTrack(receiver.track),
  rtpParameters: { transactionId: "", rtcp: { cname: "", reducedSize: false }, headerExtensions: [], codecs: [], encodings: [] },
});

const describeTransceiver = (own, transceiver) => {
  const found = [...own.transceivers].find(([, known]) => known === transceiver);
  const id = found ? found[0] : `transceiver${++lastId}`;
  own.transceivers.set(id, transceiver);
  return {
    transceiverId: id,
    mid: transceiver.mid ?? "",
    direction: transceiver.direction,
    sender: describeSender(own, transceiver.sender),
    receiver: describeReceiver(transceiver.receiver),
  };
};

const describe = ({ type, sdp }) => ({ type, sdp });

const describeCodecs = ({ codecs, headerExtensions }) => ({
  codecs,
  headerExtensions: headerExtensions.map(({ uri }) => ({ uri })),
  fecMechanisms: [],
});

const keep = (stream) => {
  for (const track of stream.getTracks()) tracks.set(track.id, track);
  return describeStream(stream, "local");
};

const methods = {
  initialize: () => null,
  createPeerConnection: ({ configuration }) => {
    const peerConnectionId = `peer${++lastId}`;
    const connection = new RTCPeerConnection(configuration);
    const own = { connection, senders: new Map(), transceivers: new Map() };
    connections.set(peerConnectionId, own);
    const tell = (event) => emit(JSON.stringify({ peerConnectionId, ...event }));
    connection.onicecandidate = ({ candidate }) => {
      if (!candidate?.candidate) return;
      tell({
        event: "onCandidate",
        candidate: {
          candidate: candidate.candidate,
          sdpMid: candidate.sdpMid,
          sdpMLineIndex: candidate.sdpMLineIndex,
        },
      });
    };
    connection.onconnectionstatechange = () =>
      tell({ event: "peerConnectionState", state: connection.connectionState });
    connection.onaddstream = ({ stream }) =>
      tell({ event: "onAddStream", ...describeStream(stream, peerConnectionId) });
    connection.ontrack = ({ track, streams, transceiver, receiver }) => {
      tracks.set(track.id, track);
      tell({
        event: "onTrack",
        track: describeTrack(track),
        streams: streams.map((it) => describeStream(it, peerConnectionId)),
        receiver: describeReceiver(receiver),
        transceiver: describeTransceiver(own, transceiver),
      });
    };
    return { peerConnectionId };
  },
  addTransceiver: (own, { mediaType, trackId, transceiverInit }) =>
    describeTransceiver(
      own,
      own.connection.addTransceiver(tracks.get(trackId) ?? mediaType, {
        direction: transceiverInit?.direction ?? "sendrecv",
        sendEncodings: transceiverInit?.sendEncodings?.map(
          ({ active, maxBitrate, maxFramerate, scaleResolutionDownBy }) =>
            JSON.parse(JSON.stringify({ active, maxBitrate, maxFramerate, scaleResolutionDownBy })),
        ),
      }),
    ),
  getTransceivers: (own) => ({
    transceivers: own.connection
      .getTransceivers()
      .map((it) => describeTransceiver(own, it)),
  }),
  createOffer: async (own) => describe(await own.connection.createOffer()),
  createAnswer: async (own) => describe(await own.connection.createAnswer()),
  getLocalDescription: (own) => describe(own.connection.localDescription),
  setLocalDescription: (own, { description }) =>
    own.connection.setLocalDescription(description),
  setRemoteDescription: (own, { description }) =>
    own.connection.setRemoteDescription(description),
  addCandidate: (own, { candidate }) => own.connection.addIceCandidate(candidate),
  rtpSenderReplaceTrack: (own, { rtpSenderId, trackId }) =>
    own.senders.get(rtpSenderId).replaceTrack(tracks.get(trackId) ?? null),
  rtpSenderSetParameters: async (own, { rtpSenderId, parameters }) => {
    const sender = own.senders.get(rtpSenderId);
    const now = sender.getParameters();
    now.encodings.forEach((encoding, at) => {
      const { active, maxBitrate, maxFramerate, scaleResolutionDownBy } =
        parameters.encodings[at];
      Object.assign(encoding, { active, maxBitrate, maxFramerate, scaleResolutionDownBy });
      for (const key in encoding) if (encoding[key] == null) delete encoding[key];
    });
    await sender.setParameters(now);
    return { result: true };
  },
  rtpTransceiverSetDirection: (own, { transceiverId, direction }) => {
    own.transceivers.get(transceiverId).direction = direction;
  },
  setCodecPreferences: (own, { transceiverId, codecs }) =>
    own.transceivers.get(transceiverId).setCodecPreferences(
      codecs.map(({ mimeType, clockRate, channels, sdpFmtpLine }) =>
        JSON.parse(
          JSON.stringify({
            mimeType,
            clockRate,
            channels: channels ?? undefined,
            sdpFmtpLine: sdpFmtpLine || undefined,
          }),
        ),
      ),
    ),
  getStats: async (own, { trackId }) => {
    const stats = [];
    for (const { id, type, timestamp, ...values } of (
      await own.connection.getStats(tracks.get(trackId))
    ).values()) {
      // A whole number would reach the plugin as another type.
      stats.push({ id, type, timestamp: Math.floor(timestamp) + 0.5, values });
    }
    return { stats };
  },
  peerConnectionClose: (own) => own.connection.close(),
  peerConnectionDispose: (own, { peerConnectionId }) => {
    own.connection.close();
    connections.delete(peerConnectionId);
  },
  getRtpSenderCapabilities: ({ kind }) =>
    describeCodecs(RTCRtpSender.getCapabilities(kind)),
  getRtpReceiverCapabilities: ({ kind }) =>
    describeCodecs(RTCRtpReceiver.getCapabilities(kind)),
  getUserMedia: async ({ constraints: { audio, video } }) =>
    keep(
      await navigator.mediaDevices.getUserMedia({
        audio: Boolean(audio),
        video: video ? { width: 1280, height: 720 } : false,
      }),
    ),
  getDisplayMedia: async () => {
    const canvas = document.createElement("canvas");
    canvas.width = 1920;
    canvas.height = 1080;
    const pen = canvas.getContext("2d");
    setInterval(() => pen.fillRect(Math.random() * 1900, Math.random() * 1000, 20, 20), 100);
    return keep(canvas.captureStream(10));
  },
  mediaStreamTrackSetEnable: ({ trackId, enabled }) => {
    tracks.get(trackId).enabled = enabled;
  },
  trackDispose: ({ trackId }) => {
    tracks.get(trackId)?.stop();
    tracks.delete(trackId);
  },
  streamDispose: () => null,
};

globalThis.answer = async (method, parameters) => {
  const known = methods[method];
  if (!known) throw new Error(`unknown method ${method}`);
  const own = connections.get(parameters?.peerConnectionId);
  return (await (own ? known(own, parameters) : known(parameters ?? {}))) ?? null;
};
