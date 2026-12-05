function cfg = TP24_config()
    cfg.name        = 'TP24';
    cfg.rawDataRoot = '/Volumes/group/Altimeter_data/TorreyPines';
    cfg.outputDir   = fullfile(fileparts(mfilename('fullpath')), '..', 'outputs');
    cfg.site        = 'TorreyPines';
    cfg.mop         = 'MOP586';
    % Instrument positions vary by depth — stored per deployment below

    k = 0;

    %% Phase 1: Altimeters only (deployed ~Nov 2023, recovered Aug 2024)
    %  Sensor IDs: 0127=5m, 0128=7m, 0130=10m, 0131=15m
    %  Coverage (verified 2026-05-20 from outputs/all L3): despite an Error-3
    %  firmware concern noted at recovery, the processed burst-median record
    %  retains valid data from ~13 Nov 2023 onward at all four depths
    %  (~2100-2800 fall-2023 samples each). The .log filenames carry the
    %  Jan-Feb 2024 service/download date, not the data start date. The 7m
    %  channel has a sparse window in Jan-Mar 2024 (~540 valid samples);
    %  the other depths are well-sampled across that period.
    %  SPLIT 2026-12-03 (HLB decision): each raw .log file is its own deployment. The
    %  Phase 1 entries used to join two files across a Jan-Feb 2024 service under one label,
    %  so chain_deployments anchored them as one deployment and never saw the service. At 5 m
    %  the sensor sat ~0.74 m higher after the Feb 2024 service (surveys within each file agree
    %  to 119 mm and 47 mm; between files +742 mm; Altimeter_Pipeline/docs/
    %  PROPOSAL_anchoring_rule_2026-12-02.md section 4). The first-file label is kept unchanged
    %  (the 7 m one carries 20240213 although its file was downloaded 19 Jan 2024); the second
    %  file is labeled by its own download date.

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_5m_20240214';
    cfg.deployments(k).depth_m          = 5;
    cfg.deployments(k).altimeterFiles   = {'20240214_162515_RANGELOGGER450kHz_ID_0127.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 8;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'local PST file; record ~13 Nov 2023 to 13 Feb 2024 (file 1 of the Phase 1 5 m pair)';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_5m_20240513';
    cfg.deployments(k).depth_m          = 5;
    cfg.deployments(k).altimeterFiles   = {'20240513_171949_RANGELOGGER450kHz_ID_0127.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 0;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'UTC file; 29 Feb to May 2024 after the Feb 2024 service; recovered/redeployed May 13 2024 (pipe exposed)';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_7m_20240213';
    cfg.deployments(k).depth_m          = 7;
    cfg.deployments(k).altimeterFiles   = {'20240119_151750_RANGELOGGER450kHz_ID_0128.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 8;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'local PST file; record ~13 Nov 2023 to 18 Jan 2024 (file 1; downloaded 19 Jan 2024)';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_7m_20240814';
    cfg.deployments(k).depth_m          = 7;
    cfg.deployments(k).altimeterFiles   = {'20240814_111056_RANGELOGGER450kHz_ID_0128.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 0;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'UTC file; after the Jan 2024 service; recovered Aug 14 2024';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_10m_20240213';
    cfg.deployments(k).depth_m          = 10;
    cfg.deployments(k).altimeterFiles   = {'20240213_150935_RANGELOGGER450kHz_ID_0130.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 8;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'local PST file; record ~13 Nov 2023 to 12 Feb 2024 (file 1)';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_10m_20240814';
    cfg.deployments(k).depth_m          = 10;
    cfg.deployments(k).altimeterFiles   = {'20240814_100146_RANGELOGGER450kHz_ID_0130.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 0;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'UTC file; after the Feb 2024 service; recovered Aug 14 2024';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_15m_20240213';
    cfg.deployments(k).depth_m          = 15;
    cfg.deployments(k).altimeterFiles   = {'20240213_164124_RANGELOGGER450kHz_ID_0131.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 8;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'local PST file; record ~16 Nov 2023 to 12 Feb 2024 (file 1)';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_15m_20240813';
    cfg.deployments(k).depth_m          = 15;
    cfg.deployments(k).altimeterFiles   = {'20240813_112413_RANGELOGGER450kHz_ID_0131.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 0;   % per ISSUE-001 verified map
    cfg.deployments(k).notes            = 'UTC file; after the Feb 2024 service; recovered Aug 13 2024; 15m pulled after this';

    %% Phase 2: Echosounders (Jul 26 - Nov 2024)
    %  3 EA400 echosounders replaced altimeters at 5m, 7m, 10m

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_5m_20240725';
    cfg.deployments(k).depth_m          = 5;
    cfg.deployments(k).altimeterFiles   = {};
    cfg.deployments(k).echosounderFiles = {'ECHO20240725_212809_169_5m.BIN'};
    cfg.deployments(k).tz_offset_hours  = 0;   % .BIN posix timestamps are already UTC

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_7m_20240725';
    cfg.deployments(k).depth_m          = 7;
    cfg.deployments(k).altimeterFiles   = {};
    cfg.deployments(k).echosounderFiles = {'ECHO20241107_115635_215_7m_1.BIN', ...
                                           'ECHO20241107_115635_215_7m_2.BIN'};
    cfg.deployments(k).tz_offset_hours  = 0;   % .BIN posix timestamps are already UTC

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_10m_20240725';
    cfg.deployments(k).depth_m          = 10;
    cfg.deployments(k).altimeterFiles   = {};
    cfg.deployments(k).echosounderFiles = {'ECHO20240725_210006_180_10m.BIN'};
    cfg.deployments(k).tz_offset_hours  = 0;   % .BIN posix timestamps are already UTC
    cfg.deployments(k).notes            = '10m echosounder stopped after ~1 month';

    k = k + 1;
    cfg.deployments(k).label            = 'MOP586_15m_20241122';
    cfg.deployments(k).depth_m          = 15;
    cfg.deployments(k).altimeterFiles   = {'20241202_160207_RANGELOGGER450kHz_ID_0208.log'};
    cfg.deployments(k).echosounderFiles = {};
    cfg.deployments(k).tz_offset_hours  = 0;   % 2024+ altimeter clock = UTC (per ISSUE-001 verified map)
    cfg.deployments(k).notes            = 'altimeter only; deployed Nov, recovered Dec 2024';

end
