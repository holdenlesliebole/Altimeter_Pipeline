function [ok, T] = check_L4_anchors_current(L4dir, opts)
%CHECK_L4_ANCHORS_CURRENT  Fail if an L4's survey anchoring would come out differently today.
%
%   ok = check_L4_anchors_current()
%   [ok, T] = check_L4_anchors_current(L4dir, strict=true, breakTest=false)
%
% WHY THIS EXISTS
%   chain_deployments resolves each deployment's survey anchor at build time and stores
%   only the resulting offset in elevation_m. The survey file it read (canonical
%   /Volumes/group/MOPS/M<mop>SM.mat) is rewritten by CDIP processing and by the datum
%   corrections, so the anchor can go stale silently (rule 20). Since 2026-12-02 L4 stamps
%   the anchor (L4.anchor, L4.anchor_rule). This check re-runs the selection rule on the
%   L4's own bursts against the live survey file and compares.
%
%   Run it before trusting L4.elevation_m, and after any change to the MOPS SM files.
%
% STATUS per survey-anchored deployment
%   current       the live survey file gives the stamped offset within 1 mm, from the same
%                 candidate surveys (Datenum, Source, File) under the stamped rule
%                 (ruleVersion "2026-12-03": median of candidates; older stamps: nearest)
%   CHANGED       the candidate set or the offset differs
%   NO_SURVEY     the live file has no survey within maxSurveyDelta_hr for it
%   NO_STAMP      the L4 predates 2026-12-02 (no L4.anchor)
%   SM_MISSING    the stamped survey file is not readable (mount down?)
% Interpolated deployments are listed with status "interpolated" (not compared: their
% offsets follow from the anchored ones). The file-level sha256 comparison is reported
% separately (sm_sha_same); a changed file with every anchor current is ok.
%
% opts.breakTest  true: add 50 mm to the first stamped survey-anchored offset in memory;
%                 the check must then report CHANGED for it (seen-to-fail test).
% Updated 2026-12-03 for the median rule.
%
% 2026-12-02.

arguments
    L4dir (1,1) string = ""
    opts.strict (1,1) logical = true
    opts.breakTest (1,1) logical = false
end
codeDir = fileparts(mfilename('fullpath'));
if L4dir == "", L4dir = fullfile(codeDir, '..', 'outputs', 'L4'); end
if exist('file_sha256', 'file') ~= 2
    addpath('/Users/holden/Documents/Scripps/Research/PUV_Pipeline/shared');
end
files = dir(fullfile(L4dir, 'L4_*.mat'));
rows = {};
broke = false;
for i = 1:numel(files)
    L = load(fullfile(files(i).folder, files(i).name), 'L4').L4;
    fn = string(files(i).name);
    if ~isfield(L, 'anchor')
        rows(end+1, :) = {fn, "", "NO_STAMP", NaN, NaN, "", "", false}; %#ok<AGROW>
        continue
    end
    r = L.anchor_rule;
    if r.method ~= "survey"
        rows(end+1, :) = {fn, "", "not_survey_method", NaN, NaN, "", "", false}; %#ok<AGROW>
        continue
    end
    if ~isfile(r.smFile)
        rows(end+1, :) = {fn, "", "SM_MISSING", NaN, NaN, "", "", false}; %#ok<AGROW>
        continue
    end
    shaSame = string(file_sha256(char(r.smFile))) == r.smFile_sha256;
    SM = load(r.smFile, 'SM').SM;
    % live survey list, same rule as chain_deployments
    sd = []; se = []; ss = string.empty(1,0); sf = string.empty(1,0);
    for k = 1:numel(SM)
        v = ~isnan(SM(k).Z1Dmean);
        if sum(v) < 3, continue; end
        e = interp1(SM(k).X1D(v), SM(k).(r.profile_field)(v), r.xShore_m, 'linear', NaN);
        if isnan(e) || e > r.surveyElevMax_m, continue; end
        sd(end+1) = SM(k).Datenum; se(end+1) = e; %#ok<AGROW>
        ss(end+1) = string(SM(k).Source); sf(end+1) = string(SM(k).File); %#ok<AGROW>
    end
    st = datetime(sd, 'ConvertFrom', 'datenum');
    A = L.anchor;
    newRule = isfield(r, 'ruleVersion') && r.ruleVersion == "2026-12-03";
    for d = 1:numel(A)
        a = A(d);
        if a.method ~= "survey"
            rows(end+1, :) = {fn, a.deploymentID, a.method, NaN, NaN, "", "", shaSame}; %#ok<AGROW>
            continue
        end
        if opts.breakTest && ~broke, a.offset_mm = a.offset_mm + 50; broke = true; end
        k = find(L.deploymentID == a.deploymentID & ~isnan(L.altitude_mm));
        tb = L.time(k);
        % live candidates, same rule as chain_deployments
        cs = []; co = []; cdt = [];
        for s = 1:numel(st)
            [dt, j] = min(abs(tb - st(s)));
            if hours(dt) < r.maxSurveyDelta_hr
                cs(end+1) = s; co(end+1) = 1000*se(s) + L.altitude_mm(k(j)); cdt(end+1) = hours(dt); %#ok<AGROW>
            end
        end
        stamped = string(a.survey_time, 'yyyy-MM-dd') + " " + a.survey_source;
        if isempty(cs)
            rows(end+1, :) = {fn, a.deploymentID, "NO_SURVEY", a.offset_mm, NaN, stamped, "", shaSame}; %#ok<AGROW>
            continue
        end
        if newRule
            liveOff = median(co);
            sameSet = numel(cs) == numel(a.candidate_times) && all(st(cs) == a.candidate_times) ...
                && all(ss(cs) == a.candidate_sources) && all(sf(cs) == a.candidate_files);
        else
            [~, j] = min(cdt); liveOff = co(j); sameSet = true;
        end
        same = sameSet && abs(liveOff - a.offset_mm) <= 1;
        live = sprintf('%d candidates', numel(cs));
        rows(end+1, :) = {fn, a.deploymentID, tern(same, "current", "CHANGED"), ...
            a.offset_mm, liveOff, stamped, string(live), shaSame}; %#ok<AGROW>
    end
end
T = cell2table(rows, 'VariableNames', {'L4', 'deployment', 'status', 'stamped_offset_mm', ...
    'live_offset_mm', 'stamped_survey', 'live_survey', 'sm_sha_same'});
bad = ismember(T.status, ["CHANGED", "NO_SURVEY", "NO_STAMP", "SM_MISSING"]);
ok = ~any(bad);
disp(T);
nCmp = sum(ismember(T.status, ["current", "CHANGED", "NO_SURVEY"]));
fprintf('check_L4_anchors_current: %d/%d survey anchors current; %d rows not current\n', ...
    sum(T.status == "current"), nCmp, sum(bad));
if opts.breakTest
    fprintf('break test: %s\n', tern(any(T.status == "CHANGED"), 'fired, as required', 'DID NOT FIRE'));
    return
end
if ~ok
    msg = sprintf('%d L4 anchor rows not current (see table)', sum(bad));
    if opts.strict, error('check_L4_anchors_current:stale', '%s', msg); else, warning('%s', msg); end
end
end

function o = tern(c, a, b), if c, o = a; else, o = b; end, end
