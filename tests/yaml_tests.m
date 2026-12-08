classdef yaml_tests < matlab.unittest.TestCase
    % Tests for BakingTray.yaml.ReadYaml and BakingTray.yaml.WriteYaml
    %
    % Run with: runtests('yaml_tests')
    %
    % The reference values in yaml_fixtures/reference_values.mat and the files in
    % yaml_fixtures/write were generated with the old (SnakeYAML based) code, so these
    % tests check that the behaviour has not changed when the code was replaced.


    properties (TestParameter)
        readFile = yaml_tests.listFiles('read')
        writeCase = yaml_tests.listWriteCases
    end %properties


    methods (TestClassSetup)
        function addToPath(obj)
            % Add BakingTray and the test fixtures to the path for the duration of the tests

            testDir = fileparts(mfilename('fullpath'));
            obj.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(testDir,'..','code')));
            obj.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(testDir,'yaml_fixtures')));
        end % addToPath
    end


    methods (Test)

        function read_matches_reference(obj,readFile)
            % Each file in yaml_fixtures/read gives the same values as the old reader

            [~,name] = fileparts(readFile);
            load(fullfile(yaml_tests.fixtureDir,'reference_values.mat'),'reference')
            result = BakingTray.yaml.ReadYaml(fullfile(yaml_tests.fixtureDir,'read',readFile));
            obj.verifyEqual(result, reference.(name))
        end % read_matches_reference


        function write_matches_reference(obj,writeCase)
            % The text written to disk is the same, ignoring line endings
            cases = writeCases;
            fname = obj.tempFile;
            BakingTray.yaml.WriteYaml(fname, cases.(writeCase));

            expected = fileread(fullfile(yaml_tests.fixtureDir,'write',[writeCase,'.yml']));
            obj.verifyEqual(strrep(fileread(fname),char(13),''), strrep(expected,char(13),''))
        end


        function write_then_read_is_stable(obj,readFile)
            % Reading, writing, and reading again gives the same values.
            % usecase_struct_01 is excluded: it has nested lists that did not survive
            % this with the old code either, and BakingTray writes nothing like it.
            obj.assumeNotEqual(readFile,'usecase_struct_01.yaml')
            first = BakingTray.yaml.ReadYaml(fullfile(yaml_tests.fixtureDir,'read',readFile));
            if ~isstruct(first)
                return
            end
            fname = obj.tempFile;
            BakingTray.yaml.WriteYaml(fname,first);
            obj.verifyEqual(BakingTray.yaml.ReadYaml(fname), first)
        end


        function missing_file_warns_and_returns_empty_struct(obj)
            % A missing file is not an error

            result = obj.verifyWarning(@() BakingTray.yaml.ReadYaml('no_such_file.yml'), ...
                'MATLAB:MATYAML:FileNotFound');
            obj.verifyEqual(result, struct())
        end % missing_file_warns_and_returns_empty_struct


        function scalar_types(obj)
            % Check that unquoted and quoted values are converted to the correct types

            in = {'1', 1; '-2.5', -2.5; '1.0E-5', 1e-5; '012', 10; '0x1A', 26; '1_000', 1000;
                  '20:30', 1230; '.inf', inf; 'yes', true; 'off', false; 'y', 'y';
                  '"12"', '12'; '''it''''s''', 'it''s'; 'D:\', 'D:\'; 'foo # comment', 'foo';
                  '~', []; '', []; '[]', []; '{}', []};

            for ii=1:size(in,1)
                result = obj.readString(['a: ',in{ii,1}]);
                obj.verifyEqual(result.a, in{ii,2}, sprintf('Failed on "%s"',in{ii,1}))
            end
        end % scalar_types


        function sequences(obj)
            % Check which sequences are returned as 2D cell arrays

            result = obj.readString('a: [[1, 2], [3, 4]]');
            obj.verifyEqual(result.a, {1,2;3,4})

            result = obj.readString(sprintf('a:\n- [1]\n- [2]'));
            obj.verifyEqual(result.a, {1;2})

            result = obj.readString('a: [[1, 2], [3]]');
            obj.verifyEqual(result.a, {{1,2},{3}})
        end % sequences


        function invalid_yaml_is_an_error(obj)
            % Mistakes in a file must not be silently accepted

            bad = {'a: [1, 2', 'a: {b: 1', 'a: "unterminated', 'a: b: c', ...
                    sprintf('a: 1\n  b: 2'), sprintf('a:\n  b: 1\n c: 2')};

            for ii=1:length(bad)
                didError = false;
                try
                    obj.readString(bad{ii});
                catch
                    didError = true;
                end
                obj.verifyTrue(didError, sprintf('No error for "%s"',bad{ii}))
            end
        end % invalid_yaml_is_an_error



        function dates_are_read_as_strings(obj)
            % The old code threw an error here
            result = obj.readString('a: 2020-01-02');
            obj.verifyEqual(result.a, '2020-01-02')
        end


        function unsupported_features_are_errors(obj)
            % Anchors, aliases, and tags are not supported

            bad = {'a: &x 1', 'a: *x', 'a: !!str 1'};
            for ii=1:length(bad)
                obj.verifyError(@() obj.readString(bad{ii}), 'BakingTray:yaml:parse')
            end
        end % unsupported_features_are_errors


        function awkward_strings_survive_a_round_trip(obj)
            % Strings containing YAML syntax must be read back unchanged

            in = {'a: b', 'x #y', '''quoted''', '"d"', '{', '- z', 'true', '1.5', ' pad ', ...
                    'C:\data\', sprintf('two\nlines'), sprintf('tab\there'), char([181,109])};
            for ii=1:length(in)
                fname = obj.tempFile;
                data = struct('a',in{ii}, 'b',{{in{ii},1}});
                BakingTray.yaml.WriteYaml(fname,data);
                obj.verifyEqual(BakingTray.yaml.ReadYaml(fname), data)
            end
        end % awkward_strings_survive_a_round_trip

    end %methods (Test)


    methods
        function fname = tempFile(obj)
            % Path to a temporary file that is deleted after the test
            tDir = obj.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            fname = fullfile(tDir.Folder,'tmp.yml');
        end

        function result = readString(obj,str)
            % Write a string to a temporary file then read it with ReadYaml

            fname = obj.tempFile;
            fid = fopen(fname,'w');
            fwrite(fid,str);
            fclose(fid);
            result = BakingTray.yaml.ReadYaml(fname);
        end % readString
    end


    methods (Static)
        function out = fixtureDir
            % Return the path to the test data

            out = fullfile(fileparts(mfilename('fullpath')),'yaml_fixtures');
        end % fixtureDir

        function out = listFiles(subDir)
            % Return the names of the YAML files in one of the test data directories

            d = dir(fullfile(yaml_tests.fixtureDir,subDir,'*ml'));
            out = {d.name};
        end % listFiles

        function out = listWriteCases
            % Return the names of the cases that have a reference output file

            out = strrep(yaml_tests.listFiles('write'),'.yml','');
        end % listWriteCases
    end %methods (Static)

end %classdef
