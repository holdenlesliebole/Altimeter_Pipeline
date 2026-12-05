function C = chain_deployments(L3dir, siteName, opts)
%CHAIN_DEPLOYMENTS  Chain multi-deployment bed level into a continuous time series.
%
% Two anchoring methods:
%   "survey"  : Anchor each deployment to the nearest jetski GPS survey
%               elevation (NAVD88). Requires survey data on server.
%   "sequential" : Anchor deployment N+1 so its first value matches
%               deployment N's last value. Assumes same-day instrument
%               swaps with no significant bed change during the gap.
%
% Inputs:
%   L3dir    : directory containing site subdirectory with L3 .mat files
%   siteName : 'SouthSIOPier', 'TorreyPines', or 'SolanaBeach'
%
% Optional name-value:
%   method          : "survey" (default) or "sequential"
%   depths          : vector of depths to include (default: all)
%   instrumentLat   : latitude (required for survey method)
%   instrumentLon   : longitude (required for survey method)
%   smFilePath      : path to SM files (default: '/Volumes/group/MOPS/')
%   maxSurveyDelta_hr : max hours between survey and nearest burst (default: 48)
%
% Output struct C:
%   .time            (datetime)
%   .bedlevel_mm     (double) — relative to first deployment baseline
%   .elevation_m     (double) — absolute NAVD88 (survey method only; NaN for sequential)
%   .altitude_mm     (double) — burst-median altitude (unchanged)
%   .bedlevel_iqr_mm (double)
%   .dzdt_mm_hr      (double)
%   .pctValid        (double)
%   .deploymentID    (string) — which deployment each burst came from
%   .method          (string)
%   .nDeployments    (scalar)
%   .offsets_mm      (double) — offset applied to each deployment
%
% Anchoring record (added 2026-12-02; rule 20: stamp what was resolved at build time).
% These record HOW each deployment was joined. They do not change any number above.
%   .anchor          (struct array, one per deployment, in chain order):
%       deploymentID, t_first, t_last   valid-burst span (naive UTC)
%       method       "survey"       offset measured from a survey within maxSurveyDelta_hr
%                    "interpolated" no survey; offset linearly interpolated in deployment
%                                   mid-time between the matched neighbors named in
%                                   interp_from (see note on deployment 1 below)
%                    "extrapolated" as interpolated, but with matched neighbors on one side only
%                    "unanchored_first" deployment 1 had no survey; its offset is 0 and,
%                                   by the existing rule, it is still used as an anchor
%                                   for interpolation of the others
%                    "none"         survey method found no survey for this deployment and
%                                   too few anchors to interpolate: offset 0 (raw join)
%                    "sequential"   sequential method (first deployment: "sequential_ref")
%       offset_mm    offset applied (same as .offsets_mm(d))
%       survey_time, survey_source (SM.Source, e.g. "Gps", "Multibeam", "Trk"),
%       survey_file  (SM.File), survey_elev_m (Z1Dmean at X_shore, m NAVD88),
%       survey_dt_hr (|survey time - nearest valid burst|), burst_time, burst_altitude_mm
%                    the anchoring pair; NaT/""/NaN unless method == "survey"
%       n_candidates number of surveys within maxSurveyDelta_hr of a valid burst
%       candidates   string, one entry per candidate: "date source z dt off"
%       candidate_offsets_mm  offset each candidate would have given (survey z + altitude
%                    of the burst nearest it), mm
%       candidate_offset_range_mm  max - min of those (NaN if < 2): how much the choice of
%                    anchor survey matters. Bed change between candidates cancels, since
%                    the sensor tracks it; what remains is survey error and sensor drift.
%                    Note: for every survey made while the sensor was logging, dt is
%                    under an hour (SM Datenum is midnight; bursts are ~20 min apart), so
%                    which in-deployment survey wins is set by burst timing against
%                    midnight, not by platform or proximity to a deployment change.
%       interp_from  "prevID|nextID" for interpolated/extrapolated, else ""
%   .anchor_boundaries (struct array, one per deployment change d-1 -> d):
%       from, to, gap_hr       last valid burst of d-1 to first valid burst of d
%       alt_prev_mm, alt_next_mm  median altitude over the last / first boundaryWindow_hr
%                              of valid bursts on either side
%       alt_change_mm          alt_next - alt_prev: sensor height change plus bed change
%                              in the gap (the two cannot be separated from the sensor)
%       offset_change_mm       offsets_mm(d) - offsets_mm(d-1)
%       joined_step_mm         step the chained bed level takes across the boundary,
%                              from the same medians: -(alt_change) + offset_change.
%                              Positive = joined record reads accretion across the change.
%       joined_step_endpoint_mm  same, from the single last and first valid bursts
%       height_step_flag       |alt_change_mm| > heightStepFlag_mm
%       anchor_status          methods of the two sides, "prev/next"
%       step_measured          true only if both sides are "survey" anchored; otherwise
%                              joined_step_mm rests on an interpolated or absent offset
%   .anchor_measured (logical per burst) true where the burst's deployment is "survey"
%   .anchor_rule     (struct) rule and inputs as resolved: method, maxSurveyDelta_hr,
%                    surveyElevMax_m, profile field, smFile, its bytes and sha256, mopNum,
%                    xShore_m, heightStepFlag_mm, boundaryWindow_hr, builtAt
%
% ANCHORING RULE 2026-12-03 (ruleVersion "2026-12-03", the default; decided by HLB,
% Altimeter_Pipeline/docs/PROPOSAL_anchoring_rule_2026-12-02.md). Survey method only:
%   offset   each survey-anchored deployment takes the MEDIAN of the offsets implied by all
%            its candidate surveys (any platform). If the sensor did not move, every candidate
%            implies the same offset; the spread is survey error plus sensor movement. The
%            survey_* fields name the candidate nearest the median. A spread above
%            rangeAlarm_mm sets .anchor(d).range_alarm and prints a warning: it is how a
%            service hidden inside one deployment was found (Torrey 5 m, Feb 2024).
%   interp   only survey-anchored deployments serve as interpolation anchors (the old rule
%            also counted an unanchored deployment 1 at offset 0).
%   joins    the record is joined across a deployment change only when both sides are
%            survey-anchored (.anchor_boundaries.joined). Elsewhere it breaks:
%              .join_segment (per burst) increments, and bedlevel_mm restarts at 0 at the
%              first valid burst of the new segment. bedlevel_mm differences are meaningful
%              only within one join_segment.
%              elevation_m is NaN for every deployment that is not survey-anchored. The
%              interpolated offset is still recorded in .anchor(d).offset_mm.
% Within one deployment nothing changes: bedlevel_mm is -(altitude change).
% ruleVersion "2026-12-02" reproduces the earlier rule (nearest survey, legacy interpolation
% anchors, every deployment joined) for comparison. The sequential method is unchanged.
%   .join_segment    (double per burst) 1, 2, ... ; constant across joined boundaries
%   .anchor(d) adds: offset_rule, range_alarm, candidate_times, candidate_sources,
%                    candidate_files, candidate_elev_m
%   .anchor_boundaries adds: joined (logical)

arguments
    L3dir (1,1) string
    siteName (1,1) string
    opts.method (1,1) string = "survey"
    opts.depths (1,:) double = []
    opts.instrumentLat (1,1) double = NaN
    opts.instrumentLon (1,1) double = NaN
    opts.smFilePath (1,1) string = "/Volumes/group/MOPS/"
    opts.maxSurveyDelta_hr (1,1) double = 48
    opts.sensorElev_m (1,1) double = NaN  % known sensor elevation (NAVD88) for sequential+absolute
    opts.mopNumber (1,1) double = NaN     % override auto-detected MOP number
    % Reporting thresholds for .anchor_boundaries (2026-12-02). They flag; they change
    % no offset. 50 mm: the 7 m service of 14 Jan 2025 moved the sensor ~270 mm; burst-
    % median altitude noise is a few mm, so 50 mm separates a re-set sensor from noise.
    opts.heightStepFlag_mm (1,1) double = 50
    opts.boundaryWindow_hr (1,1) double = 36
    opts.ruleVersion (1,1) string {mustBeMember(opts.ruleVersion, ["2026-12-03", "2026-12-02"])} = "2026-12-03"
    % 150 mm: within a deployment with a fixed sensor, Torrey candidates agree to 28 mm to
    % 119 mm; the hidden Feb 2024 5 m service gave 809 mm.
    opts.rangeAlarm_mm (1,1) double = 150
end
newRule = opts.ruleVersion == "2026-12-03";
surveyElevMax_m = -3;   % surveys shallower than this at X_shore are skipped (unchanged rule)

%% -- Load all L3 files for this site, organized by deployment time --------
siteDir = fullfile(L3dir, siteName);
L3files = dir(fullfile(siteDir, '*_L3.mat'));
if isempty(L3files)
    error('chain_deployments: no L3 files in %s', siteDir);
end

% Load each deployment's burst-averaged data
deps = struct();
nDep = 0;

for f = 1:numel(L3files)
    S = load(fullfile(L3files(f).folder, L3files(f).name));

    % Filter by depth
    if ~isempty(opts.depths) && ~any(S.dep.Depth_m == opts.depths)
        continue
    end

    % Get burst-averaged struct
    if ~isempty(S.BA_echo) && isstruct(S.BA_echo) && S.BA_echo.nBursts > 0
        BA = S.BA_echo;
    elseif ~isempty(S.BA_alt) && isstruct(S.BA_alt) && S.BA_alt.nBursts > 0
        BA = S.BA_alt;
    else
        continue
    end

    nDep = nDep + 1;
    deps(nDep).BA = BA;
    deps(nDep).depID = string(S.dep.DeploymentID);
    deps(nDep).startTime = min(BA.time);
end

if nDep == 0
    error('chain_deployments: no matching deployments found');
end

% Sort by start time
[~, order] = sort([deps.startTime]);
deps = deps(order);

fprintf('  Chaining %d deployments for %s\n', nDep, siteName);

%% -- Load survey data (for survey method) ---------------------------------
surveyDatenums = [];
surveyElevs = [];
surveySource = string.empty(1,0);
surveyFile = string.empty(1,0);
xShore = NaN;
mopNum = NaN;
smFile = "";

if opts.method == "survey" && ~isnan(opts.instrumentLat)
    [autoMop, xShore] = LatLon2MopxshoreX(opts.instrumentLat, opts.instrumentLon);
    if ~isnan(opts.mopNumber)
        mopNum = opts.mopNumber;
    else
        mopNum = round(autoMop);
    end
    smFile = fullfile(opts.smFilePath, sprintf('M%05dSM.mat', mopNum));

    if isfile(smFile)
        load(smFile, 'SM');
        for k = 1:numel(SM)
            X1D = SM(k).X1D; Z1D = SM(k).Z1Dmean;
            validX = ~isnan(Z1D);
            if sum(validX) < 3, continue; end
            elev = interp1(X1D(validX), Z1D(validX), xShore, 'linear', NaN);
            if isnan(elev) || elev > surveyElevMax_m, continue; end
            surveyDatenums(end+1) = SM(k).Datenum; %#ok
            surveyElevs(end+1) = elev; %#ok
            surveySource(end+1) = sm_str(SM(k), 'Source'); %#ok
            surveyFile(end+1) = sm_str(SM(k), 'File'); %#ok
        end
        fprintf('  Loaded %d surveys at MOP %d, X_shore=%dm\n', ...
            numel(surveyDatenums), mopNum, round(xShore));
    else
        warning('chain_deployments: SM file not found, falling back to sequential: %s', smFile);
        opts.method = "sequential";
    end
end

%% -- Compute per-deployment offsets ---------------------------------------
offsets_mm = zeros(nDep, 1);  % offset to add to each deployment's bed level
hasAbsolute = false;
anchored = false(nDep, 1);    % true where a survey within maxSurveyDelta_hr set the offset
A = repmat(struct('deploymentID', "", 't_first', NaT, 't_last', NaT, 'method', "none", ...
    'offset_mm', 0, 'survey_time', NaT, 'survey_source', "", 'survey_file', "", ...
    'survey_elev_m', NaN, 'survey_dt_hr', NaN, 'burst_time', NaT, 'burst_altitude_mm', NaN, ...
    'n_candidates', 0, 'candidates', "", 'candidate_offsets_mm', [], ...
    'candidate_offset_range_mm', NaN, 'interp_from', "", 'offset_rule', "", ...
    'range_alarm', false, 'candidate_times', NaT(1,0), 'candidate_sources', string.empty(1,0), ...
    'candidate_files', string.empty(1,0), 'candidate_elev_m', zeros(1,0)), nDep, 1);
for d = 1:nDep
    A(d).deploymentID = deps(d).depID;
    v = ~isnan(deps(d).BA.altitude_mm);
    if any(v)
        A(d).t_first = min(deps(d).BA.time(v));
        A(d).t_last  = max(deps(d).BA.time(v));
    end
end

if opts.method == "survey" && ~isempty(surveyDatenums)
    % For each deployment, find the nearest survey and compute offset
    surveyDatetimes = datetime(surveyDatenums, 'ConvertFrom', 'datenum');

    for d = 1:nDep
        BA = deps(d).BA;
        validIdx = find(~isnan(BA.altitude_mm));
        if isempty(validIdx), continue; end

        % Find nearest survey to any burst in this deployment
        bestDt = inf;
        bestSurveyElev = NaN;
        bestBurstAlt = NaN;
        bestSk = 0; bestB = 0;
        candSk = []; candDt = []; candOff = []; candB = [];

        for sk = 1:numel(surveyDatetimes)
            [dt, bIdx] = min(abs(BA.time(validIdx) - surveyDatetimes(sk)));
            if hours(dt) < opts.maxSurveyDelta_hr
                candSk(end+1) = sk; candDt(end+1) = hours(dt); %#ok<AGROW>
                candOff(end+1) = 1000*surveyElevs(sk) + BA.altitude_mm(validIdx(bIdx)); %#ok<AGROW>
                candB(end+1) = validIdx(bIdx); %#ok<AGROW>
            end
            if hours(dt) < bestDt && hours(dt) < opts.maxSurveyDelta_hr
                bestDt = hours(dt);
                bestSurveyElev = surveyElevs(sk);
                bestBurstAlt = BA.altitude_mm(validIdx(bIdx));
                bestSk = sk; bestB = validIdx(bIdx);
            end
        end
        A(d).n_candidates = numel(candSk);
        if ~isempty(candSk)
            A(d).candidates = string(strjoin(arrayfun(@(j) sprintf('%s %s z=%.3f dt=%.1fh off=%.0f', ...
                string(surveyDatetimes(candSk(j)), 'yyyy-MM-dd HH:mm'), surveySource(candSk(j)), ...
                surveyElevs(candSk(j)), candDt(j), candOff(j)), 1:numel(candSk), 'UniformOutput', false), '; '));
            A(d).candidate_offsets_mm = candOff;
            A(d).candidate_times = surveyDatetimes(candSk);
            A(d).candidate_sources = surveySource(candSk);
            A(d).candidate_files = surveyFile(candSk);
            A(d).candidate_elev_m = surveyElevs(candSk);
            if numel(candSk) >= 2
                A(d).candidate_offset_range_mm = max(candOff) - min(candOff);
                A(d).range_alarm = A(d).candidate_offset_range_mm > opts.rangeAlarm_mm;
            end
        end

        if ~isnan(bestSurveyElev) && newRule
            % 2026-12-03 rule: median of the candidates' implied offsets. survey_* fields
            % record the candidate nearest that median.
            offsets_mm(d) = median(candOff);
            [~, j] = min(abs(candOff - offsets_mm(d)));
            bestSk = candSk(j); bestB = candB(j); bestDt = candDt(j);
            bestSurveyElev = surveyElevs(bestSk); bestBurstAlt = BA.altitude_mm(bestB);
            A(d).offset_rule = sprintf('median of %d candidates', numel(candSk));
            if A(d).range_alarm
                warning('chain_deployments:rangeAlarm', ['%s: candidate offsets span %.0f mm ' ...
                    '(> %.0f mm). Sensor moved within the deployment, a service is hidden in it, ' ...
                    'or a survey is off.'], deps(d).depID, A(d).candidate_offset_range_mm, opts.rangeAlarm_mm);
            end
        elseif ~isnan(bestSurveyElev)
            % offset converts altitude to NAVD88: elev = -(alt/1000) + offset_m
            % At survey time: bestSurveyElev = -(bestBurstAlt/1000) + offset_m
            offset_m = bestSurveyElev + bestBurstAlt / 1000;
            offsets_mm(d) = offset_m * 1000;
            A(d).offset_rule = "nearest survey (2026-12-02 rule)";
        end

        if ~isnan(bestSurveyElev)
            anchored(d) = true;
            A(d).method = "survey";
            A(d).survey_time = surveyDatetimes(bestSk);
            A(d).survey_source = surveySource(bestSk);
            A(d).survey_file = surveyFile(bestSk);
            A(d).survey_elev_m = bestSurveyElev;
            A(d).survey_dt_hr = bestDt;
            A(d).burst_time = BA.time(bestB);
            A(d).burst_altitude_mm = bestBurstAlt;
            fprintf('  [%d] %s: anchored to survey (dt=%.0fhr, offset=%+.0fmm)\n', ...
                d, deps(d).depID, bestDt, offsets_mm(d));
            hasAbsolute = true;
        else
            fprintf('  [%d] %s: no survey within %dhr\n', ...
                d, deps(d).depID, opts.maxSurveyDelta_hr);
        end
    end

    % For deployments without a direct survey match, interpolate offset
    % from neighboring deployments that do have matches
    % 2026-12-03 rule: only survey-anchored deployments are interpolation anchors.
    % 2026-12-02 rule (legacy): deployment 1 counted as "matched" even without a survey,
    % entering the interpolation at offset 0.
    if newRule
        matched = anchored;
    else
        matched = offsets_mm ~= 0 | (1:nDep)' == 1;
        if ~anchored(1), A(1).method = "unanchored_first"; end
    end
    if sum(matched) >= 2 && sum(~matched) > 0
        midTimes = arrayfun(@(d) mean(datenum([d.BA.time(1), d.BA.time(end)])), deps)';
        offsets_mm(~matched) = interp1(midTimes(matched), offsets_mm(matched), ...
            midTimes(~matched), 'linear', 'extrap');
        fprintf('  Interpolated offsets for %d unmatched deployments\n', sum(~matched));
        im = find(matched);
        for d = find(~matched)'
            pv = im(midTimes(im) < midTimes(d)); nx = im(midTimes(im) > midTimes(d));
            if ~isempty(pv) && ~isempty(nx)
                A(d).method = "interpolated";
                A(d).interp_from = deps(pv(end)).depID + "|" + deps(nx(1)).depID;
            else
                % interp1 'extrap' uses the two nearest matched deployments on one side
                A(d).method = "extrapolated";
                if isempty(pv), nb = nx(1:min(2,end)); else, nb = pv(max(1,end-1):end); end
                A(d).interp_from = strjoin([deps(nb).depID], "|");
            end
        end
    end

elseif opts.method == "sequential"
    % Chain sequentially: deployment N+1 starts where N ended
    for d = 2:nDep
        prevBA = deps(d-1).BA;
        currBA = deps(d).BA;

        % Last valid altitude of previous deployment
        prevValid = find(~isnan(prevBA.altitude_mm), 1, 'last');
        currValid = find(~isnan(currBA.altitude_mm), 1, 'first');

        if ~isempty(prevValid) && ~isempty(currValid)
            % Offset so that currBA starts at the same bed level where prevBA ended
            prevEndAlt = prevBA.altitude_mm(prevValid);
            currStartAlt = currBA.altitude_mm(currValid);
            % Accumulate offsets
            offsets_mm(d) = offsets_mm(d-1) + (currStartAlt - prevEndAlt);
        else
            offsets_mm(d) = offsets_mm(d-1);
        end
        fprintf('  [%d] %s: sequential offset %+.0f mm\n', d, deps(d).depID, offsets_mm(d));
    end
    [A.method] = deal("sequential");
    A(1).method = "sequential_ref";
end
for d = 1:nDep, A(d).offset_mm = offsets_mm(d); end

% Join segments. A deployment change is joined unless the 2026-12-03 survey rule applies
% and either side lacks a survey anchor.
joinedB = true(max(nDep-1, 0), 1);
if newRule && opts.method == "survey"
    for d = 2:nDep
        joinedB(d-1) = A(d-1).method == "survey" && A(d).method == "survey";
    end
end
segOfDep = [1; 1 + cumsum(~joinedB)];

%% -- Build chained output -------------------------------------------------
allTime = datetime.empty(0,1);
allBL = [];
allElev = [];
allAlt = [];
allIQR = [];
allDzdt = [];
allPctVal = [];
allDepID = string.empty(0,1);
allSeg = zeros(0,1);

for d = 1:nDep
    BA = deps(d).BA;
    n = numel(BA.time);

    % Bed level with offset applied
    baseline = BA.altitude_mm - offsets_mm(d);
    fv = find(~isnan(baseline), 1);
    if d == 1 && ~isempty(fv)
        globalBaseline = baseline(fv);
    elseif d > 1 && ~joinedB(d-1) && ~isempty(fv)
        globalBaseline = baseline(fv);   % record breaks here: restart at 0
    end

    bl = -(baseline - globalBaseline);

    % Absolute elevation
    if hasAbsolute && newRule && opts.method == "survey" && A(d).method ~= "survey"
        elev = nan(n, 1);   % 2026-12-03 rule: absolute elevation only where survey-anchored
    elseif hasAbsolute
        % Survey-anchored: elev = -(alt/1000) + offset/1000
        elev = -(BA.altitude_mm / 1000) + offsets_mm(d) / 1000;
    elseif ~isnan(opts.sensorElev_m)
        % Known sensor elevation: bed_elev = sensor_elev - alt/1000
        elev = opts.sensorElev_m - BA.altitude_mm / 1000;
    else
        elev = nan(n, 1);
    end

    allTime = [allTime; BA.time]; %#ok
    allBL = [allBL; bl]; %#ok
    allElev = [allElev; elev]; %#ok
    allAlt = [allAlt; BA.altitude_mm]; %#ok
    allIQR = [allIQR; BA.bedlevel_iqr_mm]; %#ok
    allDzdt = [allDzdt; BA.dzdt_mm_hr]; %#ok
    allPctVal = [allPctVal; BA.pctValid]; %#ok
    allDepID = [allDepID; repmat(deps(d).depID, n, 1)]; %#ok
    allSeg = [allSeg; repmat(segOfDep(d), n, 1)]; %#ok
end

C.time = allTime;
C.bedlevel_mm = allBL;
C.elevation_m = allElev;
C.altitude_mm = allAlt;
C.bedlevel_iqr_mm = allIQR;
C.dzdt_mm_hr = allDzdt;
C.pctValid = allPctVal;
C.deploymentID = allDepID;
C.method = opts.method;
C.nDeployments = nDep;
C.offsets_mm = offsets_mm;
C.join_segment = allSeg;

%% -- Anchoring record (2026-12-02) ----------------------------------------
C.anchor = A;
C.anchor_measured = false(numel(allTime), 1);
for d = 1:nDep
    if A(d).method == "survey", C.anchor_measured(allDepID == deps(d).depID) = true; end
end
Bd = repmat(struct('from', "", 'to', "", 'gap_hr', NaN, 'alt_prev_mm', NaN, 'alt_next_mm', NaN, ...
    'alt_change_mm', NaN, 'offset_change_mm', NaN, 'joined_step_mm', NaN, ...
    'joined_step_endpoint_mm', NaN, 'height_step_flag', false, 'anchor_status', "", ...
    'step_measured', false, 'joined', true), max(nDep-1, 0), 1);
for d = 2:nDep
    P = deps(d-1).BA; N = deps(d).BA;
    vp = find(~isnan(P.altitude_mm)); vn = find(~isnan(N.altitude_mm));
    b = struct('from', deps(d-1).depID, 'to', deps(d).depID, 'gap_hr', NaN, ...
        'alt_prev_mm', NaN, 'alt_next_mm', NaN, 'alt_change_mm', NaN, ...
        'offset_change_mm', offsets_mm(d) - offsets_mm(d-1), 'joined_step_mm', NaN, ...
        'joined_step_endpoint_mm', NaN, 'height_step_flag', false, ...
        'anchor_status', A(d-1).method + "/" + A(d).method, ...
        'step_measured', A(d-1).method == "survey" && A(d).method == "survey", ...
        'joined', joinedB(d-1));
    if ~isempty(vp) && ~isempty(vn)
        tp = P.time(vp(end)); tn = N.time(vn(1));
        b.gap_hr = hours(tn - tp);
        b.alt_prev_mm = median(P.altitude_mm(vp(P.time(vp) > tp - hours(opts.boundaryWindow_hr))));
        b.alt_next_mm = median(N.altitude_mm(vn(N.time(vn) < tn + hours(opts.boundaryWindow_hr))));
        b.alt_change_mm = b.alt_next_mm - b.alt_prev_mm;
        b.joined_step_mm = -b.alt_change_mm + b.offset_change_mm;
        b.joined_step_endpoint_mm = -(N.altitude_mm(vn(1)) - P.altitude_mm(vp(end))) + b.offset_change_mm;
        b.height_step_flag = abs(b.alt_change_mm) > opts.heightStepFlag_mm;
    end
    Bd(d-1) = b;
end
C.anchor_boundaries = Bd;
smBytes = NaN; smSha = "";
if smFile ~= "" && isfile(smFile)
    dd = dir(smFile); smBytes = dd.bytes;
    if exist('file_sha256', 'file') == 2, smSha = string(file_sha256(char(smFile))); end
end
C.anchor_rule = struct('method', opts.method, 'maxSurveyDelta_hr', opts.maxSurveyDelta_hr, ...
    'surveyElevMax_m', surveyElevMax_m, 'profile_field', "Z1Dmean", ...
    'ruleVersion', opts.ruleVersion, ...
    'selection', tern(newRule, "median of the offsets implied by every survey within maxSurveyDelta_hr of a valid burst, any platform", ...
        "survey nearest in time to any valid burst, within maxSurveyDelta_hr, any platform"), ...
    'interpolation_anchors', tern(newRule, "survey-anchored deployments only", "offset ~= 0 or deployment 1 (legacy)"), ...
    'join_rule', tern(newRule && opts.method == "survey", "joined only where both sides are survey-anchored; elevation_m NaN where not survey-anchored", "every deployment change joined"), ...
    'rangeAlarm_mm', opts.rangeAlarm_mm, ...
    'smFile', string(smFile), 'smFile_bytes', smBytes, 'smFile_sha256', smSha, ...
    'mopNum', mopNum, 'xShore_m', xShore, 'heightStepFlag_mm', opts.heightStepFlag_mm, ...
    'boundaryWindow_hr', opts.boundaryWindow_hr, ...
    'builtAt', string(datetime('now', 'TimeZone', 'UTC', 'Format', 'yyyy-MM-dd''T''HH:mm:ss''Z''')));
for i = 1:numel(Bd)
    if Bd(i).height_step_flag
        fprintf('  HEIGHT STEP %s -> %s: altitude %+.0f mm, joined bed step %+.0f mm (%s, %s)\n', ...
            Bd(i).from, Bd(i).to, Bd(i).alt_change_mm, Bd(i).joined_step_mm, Bd(i).anchor_status, ...
            tern(Bd(i).joined, "joined", "record breaks"));
    end
end

fprintf('  Chained: %d total bursts, method=%s\n', numel(allTime), opts.method);
end

function v = sm_str(S, f)
% String value of SM field f, "" if absent.
    if isfield(S, f) && ~isempty(S.(f)), v = string(S.(f)); else, v = ""; end
    if numel(v) > 1, v = strjoin(v, ","); end
end

function o = tern(c, a, b), if c, o = a; else, o = b; end, end
