function cases = writeCases
    % Data structures used by yaml_tests to check BakingTray.yaml.WriteYaml
    %
    % function cases = writeCases
    %
    % Outputs
    % cases - structure. Each field is a structure that is written to YAML.


    % Layout and number formatting
    cases.scalars = struct('str','abc', 'emptyStr','', 'emptyNum',[], 'one',1, 'small',0.05, ...
        'big',100000000, 'tiny',1e-5, 'negative',-12.5, 'precise',18.654815017600001, ...
        'notANumber',nan, 'negInf',-inf, 'integer',int32(3), 'yes',true, 'no',false);

    cases.arrays = struct('row',[1,2,3], 'column',[1;2], 'matrix',eye(3), 'logicalRow',[true,false], ...
        'emptyCell',{{}}, 'strings',{{'red','green'}}, 'numberCell',{{1,2}}, ...
        'cellMatrix',{{1,0;0,1}}, 'longRow',1:40);

    % Strings that must be quoted if they are to be read back as strings
    cases.quoting.inList = {'12','true','null','@x','a: b','#h','- y','x y ',' z','[a]','D:\', ...
        'y','no','2020/02/21 10:21:31','it''s','a,b','{','~','1:30','.5','0x1A'};
    cases.quoting.user = '@slicer';
    cases.quoting.path = 'D:\';
    cases.quoting.time = '2020/02/21 10:21:31';
    cases.quoting.mode = 'tiled: manual ROI';
    cases.quoting.version = 'ScanImage v5.6.0 on MATLAB 9.3.0.713579 (R2017b)';

    % The sort of thing BakingTray saves
    cases.recipe.sample = struct('ID','', 'objectiveName','nikon 16x');
    cases.recipe.mosaic = struct('numSections',250, 'sliceThickness',0.04, ...
        'sampleSize',struct('X',17.98,'Y',13.11), 'scanmode','tile', 'tilesToRemove',-1);

    cases.nested.a.b.c = 1;
    cases.nested.a.d = 'e';
    cases.nested.emptyStruct = struct();
    cases.nested.listOfStructs = {struct('x',1,'y',2), struct('x',3,'y',struct('z',4))};

    cases.flatOnly = struct('X',2, 'Y',2);
