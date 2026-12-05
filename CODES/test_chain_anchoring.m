function ok = test_chain_anchoring(L4file)
%TEST_CHAIN_ANCHORING  Tests for chain_deployments' survey anchoring and the record it stamps.
%
%   ok = test_chain_anchoring()                 synthetic closure + break tests only
%   ok = test_chain_anchoring(L4file)           also the Torrey 7 m regression on an L4 file
%                                               (outputs/L4/L4_TP_7m.mat built 2026-12-03 or
%                                               later), with its break test
%
% WHY THIS EXISTS
%   At Torrey 7 m the joined record read +12 cm over winter 2024-25 while the bed lowered
%   (Paper_2/docs/RESULTS_nearbed_followup_2026-11-22.md, Test 4a). MOP586_7m_20241122 had
%   no survey within 48 h and took an interpolated offset; the sensor was re-set ~0.27 m
%   closer to the bed at the 14 Jan 2025 service. The anchoring rule of 2026-12-03 (HLB,
%   Altimeter_Pipeline/docs/PROPOSAL_anchoring_rule_2026-12-02.md) anchors each deployment to
%   the median of its candidate surveys, uses only survey-anchored deployments for
%   interpolation, and joins the record only where both sides are survey-anchored.
%
% 1. SYNTHETIC CLOSURE. Three fake deployments at the 7 m frame position with a flat bed at
%    -6.500 m NAVD88, written as L3 files with a fake M00586SM.mat in a temp folder:
%      D1  1-31 Jan 2025, altitude 1100 mm, Gps survey 10 Jan          -> "survey"
%      D2  5-28 Feb 2025, altitude 1100 mm, no survey within 48 h      -> "interpolated"
%      D3  5-31 Mar 2025, sensor re-set 270 mm lower (altitude 830 mm);
%          Multibeam survey 10 Mar (z -6.500), Gps survey 20 Mar (z -6.400)
%    Scenarios (expected values derived by hand below, not from the code under test):
%      "rule"      2026-12-03 rule: median anchors, breaks at D1|D2 and D2|D3
%      "legacy"    ruleVersion "2026-12-02": nearest survey, every change joined
%      "d1_none"   the D1 survey removed: with one anchor left nothing is interpolated
%                  (the legacy rule would have used D1 at offset 0 as an anchor)
%      "alarm"     the 20 Mar Gps survey at -6.200 m: D3 candidates span 300 mm -> alarm
% 2. BREAK TESTS on the "rule" scenario. Each perturbs one input; an assertion must fail:
%      a survey added on 16 Feb (D2 anchored; joins change); the re-set shrunk to 30 mm
%      (no height-step flag); the D1 survey raised 50 mm (offset wrong).
% 3. REGRESSION (if L4file given). Torrey 7 m, 20241122 -> 20250114. Break: the loaded
%    joined flag is set true in memory.
%
% Units: mm for altitude/offset/steps, m NAVD88 for elevations. 2026-12-02, rule 2026-12-03.

if nargin < 1, L4file = ""; end
codeDir = fileparts(mfilename('fullpath'));
addpath(codeDir);
R = '/Users/holden/Documents/Scripps/Research';
addpath(fullfile(R, 'toolbox')); addpath(fullfile(R, 'Beach_Change_Observation', 'mop'));
addpath(fullfile(R, 'PUV_Pipeline', 'shared'));
fprintf('\n=== test_chain_anchoring ===\n');
ok = true;

% ---- 1. synthetic closure -------------------------------------------------------------
for sc = ["rule", "legacy", "d1_none", "alarm"]
    [nP, nT] = run_synth(sc, "none", true);
    fprintf('synthetic %-8s: %d/%d assertions pass\n', sc, nP, nT);
    ok = ok && nP == nT;
end

% ---- 2. break tests -------------------------------------------------------------------
brk = ["survey_in_D2", "small_reset", "D1_survey_plus50mm"];
nFired = 0;
for b = brk
    [nP, nT] = run_synth("rule", b, false);
    fired = nP < nT;
    nFired = nFired + fired;
    fprintf('break %-20s: %d/%d pass -> %s\n', b, nP, nT, tern(fired, 'fired', 'DID NOT FIRE'));
end
fprintf('break tests fired: %d/%d\n', nFired, numel(brk));
ok = ok && nFired == numel(brk);

% ---- 3. Torrey 7 m regression ---------------------------------------------------------
if L4file ~= ""
    L4 = load(L4file, 'L4').L4;
    [nP, nT] = check_tp7(L4, true);
    fprintf('Torrey 7 m regression: %d/%d assertions pass\n', nP, nT);
    ok = ok && nP == nT;
    L4b = L4;
    k = find([L4b.anchor_boundaries.to] == "MOP586_7m_20250114");
    L4b.anchor_boundaries(k).joined = true;
    [nPb, nTb] = check_tp7(L4b, false);
    fprintf('Torrey 7 m break (joined set true): %d/%d pass -> %s\n', nPb, nTb, tern(nPb < nTb, 'fired', 'DID NOT FIRE'));
    ok = ok && nPb < nTb;
end

fprintf('%s\n', repmat('-', 1, 54));
if ok, fprintf('ALL PASS\n'); else, error('test_chain_anchoring:FAIL', 'assertion failed'); end
end

% =======================================================================================
function [nP, nT] = run_synth(sc, brk, verbose)
lat = 32.93048; lon = -117.26420;        % run_L4.m Torrey 7 m frame
tmp = tempname; site = "TorreyPines";
mkdir(fullfile(tmp, 'L3', site)); mkdir(fullfile(tmp, 'MOPS'));
c = onCleanup(@() rmdir(tmp, 's'));

zb = -6.500;                              % bed, m NAVD88, flat in x and constant in time
reset_mm = 270; if brk == "small_reset", reset_mm = 30; end
mk = @(t0, t1, alt, id) write_L3(fullfile(tmp, 'L3', site), id, t0, t1, alt);
mk(datetime(2025,1,1), datetime(2025,1,31), 1100, "SYN_7m_D1");
mk(datetime(2025,2,5), datetime(2025,2,28), 1100, "SYN_7m_D2");
mk(datetime(2025,3,5), datetime(2025,3,31), 1100 - reset_mm, "SYN_7m_D3");

d1z = zb; if brk == "D1_survey_plus50mm", d1z = zb + 0.050; end
zg = -6.400; if sc == "alarm", zg = -6.200; end
S = {datetime(2025,1,10), d1z, "Gps"; datetime(2025,3,10), zb, "Multibeam"; datetime(2025,3,20), zg, "Gps"};
if sc == "d1_none", S(1, :) = []; end
if brk == "survey_in_D2", S(end+1, :) = {datetime(2025,2,16), zb, "Gps"}; end
x = 0:1:800;
SM = struct('Datenum', {}, 'X1D', {}, 'Z1Dmean', {}, 'Source', {}, 'File', {});
for k = 1:size(S, 1)
    SM(k).Datenum = datenum(S{k,1}); SM(k).X1D = x; SM(k).Z1Dmean = S{k,2} + 0*x;
    SM(k).Source = char(S{k,3}); SM(k).File = sprintf('syn_%d.llh', k);
end
[mop, ~] = LatLon2MopxshoreX(lat, lon);
save(fullfile(tmp, 'MOPS', sprintf('M%05dSM.mat', round(mop))), 'SM');

rv = "2026-12-03"; if sc == "legacy", rv = "2026-12-02"; end
cmd = sprintf(['chain_deployments(fullfile(tmp,''L3''), site, method="survey", depths=7, ' ...
    'instrumentLat=lat, instrumentLon=lon, smFilePath=string(fullfile(tmp,''MOPS''))+filesep, ruleVersion="%s")'], rv);
[~, C] = evalc(cmd);

% hand-derived expectations
alt3 = 1100 - reset_mm;
off1 = 1000*zb + 1100;                          % D1: true bed + altitude = -5400 mm
offMB = 1000*zb + alt3;                         % D3 from Multibeam 10 Mar
offG = 1000*zg + alt3;                          % D3 from Gps 20 Mar
off3 = median([offMB offG]);                    % 2026-12-03 rule
if sc == "legacy", off3 = offMB; end            % nearest survey; Multibeam wins the tie
mid1 = datenum(2025,1,16); mid2 = datenum(2025,2,16,12,0,0); mid3 = datenum(2025,3,18);
off2 = off1 + (mid2 - mid1)/(mid3 - mid1)*(off3 - off1);   % (31.5/61) of the way
alt_change = -reset_mm;
A = C.anchor; B = C.anchor_boundaries; r = C.anchor_rule;
iD = @(n) C.deploymentID == "SYN_7m_D" + n;
first = @(v, m) v(find(m, 1));

switch sc
case "rule"
    t = {
     'D1 survey, median of 1 = z + alt',   A(1).method == "survey" && abs(A(1).offset_mm - off1) < 0.5
     'D2 interpolated from D1|D3',         A(2).method == "interpolated" && A(2).interp_from == "SYN_7m_D1|SYN_7m_D3"
     'D2 offset hand value (+-0.5)',       abs(A(2).offset_mm - off2) < 0.5
     'D3 offset = median of 2 (+-0.5)',    A(3).method == "survey" && abs(A(3).offset_mm - off3) < 0.5
     'D3 two candidates, range 100 mm',    A(3).n_candidates == 2 && abs(A(3).candidate_offset_range_mm - 100) < 0.5 && ~A(3).range_alarm
     'D3 candidate list stamped',          isequal(A(3).candidate_sources, ["Multibeam" "Gps"]) && numel(A(3).candidate_times) == 2
     'D1->D2 no height flag',              ~B(1).height_step_flag && abs(B(1).alt_change_mm) < 0.5
     'D2->D3 height flag, alt change',     B(2).height_step_flag && abs(B(2).alt_change_mm - alt_change) < 0.5
     'neither boundary joined',            ~B(1).joined && ~B(2).joined && ~B(2).step_measured
     'join_segment 1,2,3',                 all(C.join_segment(iD(1)) == 1) && all(C.join_segment(iD(2)) == 2) && all(C.join_segment(iD(3)) == 3)
     'bedlevel restarts at 0 in D2, D3',   first(C.bedlevel_mm, iD(2)) == 0 && first(C.bedlevel_mm, iD(3)) == 0 && all(abs(C.bedlevel_mm) < 1e-9)
     'elevation NaN in D2 only',           all(isnan(C.elevation_m(iD(2)))) && all(isfinite(C.elevation_m(iD(1)))) && all(isfinite(C.elevation_m(iD(3))))
     'D1 elevation = bed -6.500 (+-1 mm)', all(abs(C.elevation_m(iD(1)) - zb) < 0.001)
     'D3 elevation = -alt + median off',   all(abs(C.elevation_m(iD(3)) - (-alt3 + off3)/1000) < 0.001)
     'burst flag = deployment survey',     all(C.anchor_measured == ~iD(2))
     'rule stamped',                       r.ruleVersion == "2026-12-03" && strlength(r.smFile_sha256) == 64 && r.rangeAlarm_mm == 150
    };
case "legacy"
    t = {
     'D3 anchored to Multibeam (nearest)',  A(3).survey_source == "Multibeam" && abs(A(3).offset_mm - offMB) < 0.5
     'D2 offset hand value (+-0.5)',        abs(A(2).offset_mm - off2) < 0.5
     'every boundary joined, 1 segment',    all([B.joined]) && all(C.join_segment == 1)
     'D2 elevation interpolated, finite',   all(isfinite(C.elevation_m(iD(2))))
     'joined step D2->D3 = -alt + doff',    abs(B(2).joined_step_mm - (-alt_change + off3 - off2)) < 0.5
     'rule stamped legacy',                 r.ruleVersion == "2026-12-02"
    };
case "d1_none"
    t = {
     'D1 and D2 not anchored or interpolated', A(1).method == "none" && A(2).method == "none" && A(1).offset_mm == 0
     'D3 survey anchored',                  A(3).method == "survey"
     'elevation only in D3',                all(isnan(C.elevation_m(~iD(3)))) && all(isfinite(C.elevation_m(iD(3))))
     'three segments',                      max(C.join_segment) == 3
    };
case "alarm"
    t = {
     'D3 range 300 mm, alarm set',          abs(A(3).candidate_offset_range_mm - 300) < 0.5 && A(3).range_alarm
     'D1 no alarm',                         ~A(1).range_alarm
    };
end
pass = cellfun(@logical, t(:,2));
nP = sum(pass); nT = numel(pass);
if verbose || nP < nT
    for i = 1:nT, if verbose || ~pass(i), fprintf('  [%s] %s\n', tern(pass(i), 'PASS', 'FAIL'), t{i,1}); end, end
end
end

% =======================================================================================
function write_L3(dirp, id, t0, t1, alt_mm)
dep = struct('Depth_m', 7, 'DeploymentID', char(id));
tt = (t0:minutes(20):t1)';
n = numel(tt);
BA_alt = struct('nBursts', n, 'time', tt, 'altitude_mm', alt_mm + zeros(n,1), ...
    'bedlevel_iqr_mm', 5 + zeros(n,1), 'dzdt_mm_hr', zeros(n,1), 'pctValid', 100 + zeros(n,1));
BA_echo = [];
save(fullfile(dirp, id + "_L3.mat"), 'dep', 'BA_alt', 'BA_echo');
end

% =======================================================================================
function [nP, nT] = check_tp7(L4, verbose)
% Torrey 7 m, 20241122 -> 20250114. The 28 Jan Gps and 31 Jan Multibeam surveys and the
% ~-0.27 m re-set are from Paper_2/docs/RESULTS_nearbed_followup_2026-11-22.md, Test 4a.
A = L4.anchor; B = L4.anchor_boundaries;
a3 = A([A.deploymentID] == "MOP586_7m_20241122");
a4 = A([A.deploymentID] == "MOP586_7m_20250114");
b = B([B.to] == "MOP586_7m_20250114");
k3 = L4.deploymentID == "MOP586_7m_20241122"; k4 = L4.deploymentID == "MOP586_7m_20250114";
f4 = find(k4 & isfinite(L4.bedlevel_mm), 1);
t = {
 'L4 carries anchor fields',               all(isfield(L4, {'anchor','anchor_boundaries','anchor_measured','anchor_rule','join_segment'}))
 'rule 2026-12-03 stamped',                L4.anchor_rule.ruleVersion == "2026-12-03"
 '20241122 interpolated, no candidates',   a3.method == "interpolated" && a3.n_candidates == 0
 '20241122 elevation_m all NaN',           all(isnan(L4.elevation_m(k3)))
 '20250114 survey, median of Gps+Multibeam', a4.method == "survey" && a4.n_candidates == 2 && ...
                                           abs(a4.offset_mm - mean(a4.candidate_offsets_mm)) < 0.5 && ...
                                           all(ismember(["Gps" "Multibeam"], a4.candidate_sources))
 '20250114 candidates 28 and 31 Jan 2025', all(ismember([datetime(2025,1,28) datetime(2025,1,31)], dateshift(a4.candidate_times,'start','day')))
 'boundary flagged as a height step',      b.height_step_flag && b.alt_change_mm < -250
 'boundary not measured, not joined',      ~b.step_measured && ~b.joined
 'join_segment increments at boundary',    max(L4.join_segment(k3)) < min(L4.join_segment(k4))
 'bedlevel restarts at 0 in 20250114',     ~isempty(f4) && L4.bedlevel_mm(f4) == 0
 'interpolated bursts not "measured"',     ~any(L4.anchor_measured(k3))
};
pass = cellfun(@logical, t(:,2));
nP = sum(pass); nT = numel(pass);
if verbose || nP < nT
    for i = 1:nT, if verbose || ~pass(i), fprintf('  [%s] %s\n', tern(pass(i), 'PASS', 'FAIL'), t{i,1}); end, end
end
end

function o = tern(c, a, b), if c, o = a; else, o = b; end, end
